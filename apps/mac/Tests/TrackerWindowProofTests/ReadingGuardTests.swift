import Foundation
import Synchronization
import Testing
import TrackerCollect
import TrackerCore
import TrackerTestSupport

@testable import TrackerWindowProof

@Suite struct ReadingGuardTests {
  private static let skipped = TimedReading(at: 5, content: .skipped)

  private static let windows = InventedWindows(
    folder: "/sample/invented", names: ["Tended proof"], form: .oneName)

  private let processes = FakeProcesses([41: 100, 42: 100, 43: 90])
  private let guardian: ReadingGuard

  init() {
    guardian = ReadingGuard(processes: processes.table)
  }

  private static func app(_ processID: Int32) -> FrontApp {
    FrontApp(
      processID: processID, bundleID: "dev.example.editor", name: "Editor", declaresWebAddresses: true,
      manifestParent: nil, startAddress: nil)
  }

  private static func reading(title: String? = "Tended proof", document: String? = nil, webAddressApps: [String] = [])
    -> WindowReading
  {
    WindowReading(
      app: "dev.example.editor", appName: "Editor", webAddressApps: webAddressApps, declaresWebAddresses: true,
      manifestParent: "dev.example.parent", startAddress: "http://allowed.localhost/", title: title,
      document: document, documentKind: document == nil ? nil : .file,
      tab: nil)
  }

  private func kept(_ processID: Int32, _ reading: WindowReading = reading()) async -> TimedReading {
    await guardian.reading(at: 5, of: Self.app(processID)) { app in
      #expect(app.processID == processID)
      return TakenReading(reading: reading, failure: nil)
    }.timed
  }

  private func expectSkippedAndNotRead(_ app: FrontApp?) async {
    let kept = await guardian.reading(at: 5, of: app) { _ in
      Issue.record("It was read")
      return TakenReading(reading: Self.reading(), failure: nil)
    }
    #expect(kept.timed == Self.skipped)
    #expect(kept.failure == nil)
    #expect(!kept.showedOther)
  }

  @Test(arguments: [nil, "/sample/invented/a.txt"])
  func aProcessTheProofStartedIsKeptWhole(document: String?) async {
    let given = Self.reading(document: document, webAddressApps: ["com.google.Chrome"])
    guardian.enter(42, startedAt: 100, showing: Self.windows)
    #expect(await kept(42, given) == TimedReading(at: 5, content: .reading(given)))
  }

  @Test(arguments: [0, 1, 41, 43, -42] as [Int32])
  func anyOtherProcessIsSkippedAndNotRead(processID: Int32) async {
    guardian.enter(42, startedAt: 100, showing: Self.windows)
    await expectSkippedAndNotRead(Self.app(processID))
  }

  @Test func withNoAppInFrontNothingIsRead() async {
    await expectSkippedAndNotRead(nil)
  }

  @Test func onlyAProcessThatStartedAfterTheProofAskedForItIsOfTheProof() {
    #expect(processes.table.entrance(of: 42, askedAt: 100) == .entered(startedAt: 100))
    #expect(processes.table.entrance(of: 43, askedAt: 100) == .ranBefore)
    #expect(processes.table.entrance(of: 7, askedAt: 100) == .ended)
  }

  @Test(arguments: [42, 7] as [Int32])
  func aProcessThatDidNotStartAtTheGivenTimeIsNeverRead(processID: Int32) async {
    guardian.enter(processID, startedAt: 99, showing: Self.windows)
    #expect(!guardian.mayRead(processID))
    processes.start(processID, at: 200)
    await expectSkippedAndNotRead(Self.app(processID))
  }

  @Test(arguments: [true, false])
  func aProcessThatEndedLeavesAndItsIdentifierPassesForNoOther(isTold: Bool) async {
    guardian.enter(42, startedAt: 100, showing: Self.windows)
    processes.end(42)
    if isTold { processes.tellFirstEnd(of: 42) }
    await expectSkippedAndNotRead(Self.app(42))
    processes.start(42, at: 200)
    await expectSkippedAndNotRead(Self.app(42))
    #expect(!guardian.mayRead(42))
  }

  @Test func anIdentifierThatWentToAnotherProcessUnseenIsSkipped() async {
    guardian.enter(42, startedAt: 100, showing: Self.windows)
    processes.start(42, at: 200)
    await expectSkippedAndNotRead(Self.app(42))
  }

  @Test func aLaterProcessOfTheProofWithTheSameIdentifierIsReadAgain() async {
    guardian.enter(42, startedAt: 100, showing: Self.windows)
    processes.end(42)
    await expectSkippedAndNotRead(Self.app(42))
    processes.start(42, at: 200)
    guardian.enter(42, startedAt: 200, showing: Self.windows)
    #expect(await kept(42).content == .reading(Self.reading()))
  }

  @Test func theLateNewsOfAnEndLeavesTheNextProcessOnTheList() {
    guardian.enter(42, startedAt: 100, showing: Self.windows)
    processes.start(42, at: 200)
    guardian.enter(42, startedAt: 200, showing: Self.windows)
    processes.tellFirstEnd(of: 42)
    #expect(guardian.mayRead(42))
  }

  @Test func aProcessThatEndsWhileItIsReadLeavesNothing() async {
    guardian.enter(42, startedAt: 100, showing: Self.windows)
    let kept = await guardian.reading(at: 5, of: Self.app(42)) { _ in
      processes.start(42, at: 200)
      return TakenReading(reading: Self.reading(), failure: .noAnswer)
    }
    #expect(kept.timed == Self.skipped)
    #expect(kept.failure == nil)
  }

  @Test(arguments: [
    reading(title: "Private diary"), reading(document: "/sample/private/diary.txt"),
    reading(title: "Private diary", document: "/sample/invented/a.txt"),
    reading(title: nil, document: "/sample/invented-other/a.txt"),
  ])
  func whatIsNotOfTheProofIsSkippedAndTheProcessIsReadNoMore(shown: WindowReading) async {
    guardian.enter(42, startedAt: 100, showing: Self.windows)
    #expect(guardian.mayRead(42))
    let kept = await guardian.reading(at: 5, of: Self.app(42)) { _ in TakenReading(reading: shown, failure: nil) }
    #expect(kept.timed == Self.skipped)
    #expect(kept.showedOther)
    #expect(!guardian.mayRead(42))
    await expectSkippedAndNotRead(Self.app(42))
  }

  @Test func aWindowThatShowsNothingYetIsSkippedAndReadAgain() async {
    guardian.enter(42, startedAt: 100, showing: Self.windows)
    let kept = await guardian.reading(at: 5, of: Self.app(42)) { _ in
      TakenReading(reading: Self.reading(title: nil), failure: nil)
    }
    #expect(kept.timed == Self.skipped)
    #expect(!kept.showedOther)
    #expect(await self.kept(42).content == .reading(Self.reading()))
  }

  @Test func aProcessThatIsLetGoIsOnTheListNoMore() async {
    guardian.enter(42, startedAt: 100, showing: Self.windows)
    guardian.letGo(42)
    #expect(!guardian.mayRead(42))
    await expectSkippedAndNotRead(Self.app(42))
  }

  @Test func whyAWindowWasNotReadIsKept() async {
    guardian.enter(42, startedAt: 100, showing: Self.windows)
    let kept = await guardian.reading(at: 5, of: Self.app(42)) { _ in
      TakenReading(reading: Self.reading(), failure: .noAnswer)
    }
    #expect(kept.failure == .noAnswer)
  }

  @Test(arguments: [
    (
      ["dev.example.browser", "com.google.Chrome", "com.googlecode.iterm2"],
      ["com.google.Chrome", "com.googlecode.iterm2", "proof.other-browser"]
    ),
    (["com.googlecode.iterm2", "dev.example.browser"], ["com.googlecode.iterm2", "proof.other-browser"]),
    (["com.googlecode.iterm2"], ["com.googlecode.iterm2"]),
    (["dev.example.browser", "dev.example.other"], ["proof.other-browser"]),
    ([], []),
  ])
  func onlyTheAppsOfTheProofAreNamed(listed: [String], kept: [String]) async {
    guardian.enter(41, startedAt: 100, showing: Self.windows)
    #expect(
      await self.kept(41, Self.reading(webAddressApps: listed)).content == .reading(Self.reading(webAddressApps: kept)))
  }
}

@Suite struct CutListTests {
  @Test func iTermBesideAnotherBrowserKeepsTheKindOfAnEditor() async {
    let guardian = ReadingGuard(processes: FakeProcesses([41: 100]).table)
    let windows = InventedWindows(folder: "/sample/invented", names: ["Tended proof"], form: .oneName)
    guardian.enter(41, startedAt: 100, showing: windows)
    let app = FrontApp(
      processID: 41, bundleID: "dev.example.editor", name: nil, declaresWebAddresses: false, manifestParent: nil,
      startAddress: nil)
    let kept = await guardian.reading(at: 5, of: app) { app in
      let reading = WindowReading(
        app: app.bundleID, appName: nil, webAddressApps: ["com.googlecode.iterm2", "dev.example.browser"],
        declaresWebAddresses: false, manifestParent: nil, startAddress: nil, title: "Tended proof", document: nil,
        documentKind: nil, tab: nil)
      return TakenReading(reading: reading, failure: nil)
    }
    guard case .reading(let reading) = kept.timed.content else {
      Issue.record("It was skipped")
      return
    }
    #expect(WindowPrivacy.kind(of: reading) == .other)
  }
}

@Suite(.timeLimit(.minutes(1))) struct ProcessTableTests {
  @Test func theEndOfARealProcessIsSeenAndTold() async throws {
    let table = ProcessTable.system
    let asked = Int64(Date.now.timeIntervalSince1970 * 1000)
    let process = Process()
    process.executableURL = URL(filePath: "/bin/cat")
    process.standardInput = Pipe()
    let end = ProcessEnd(watching: process)
    try process.run()
    let started = try #require(table.startTime(process.processIdentifier))
    #expect(started >= asked)
    #expect(started <= Int64(Date.now.timeIntervalSince1970 * 1000))
    #expect(table.startTime(process.processIdentifier) == started)

    let (ends, continuation) = AsyncStream.makeStream(of: Void.self)
    table.whenEnded(process.processIdentifier) { continuation.finish() }
    process.terminate()
    for await _ in ends {}
    await end.wait()
    #expect(table.startTime(process.processIdentifier) == nil)
  }

  @Test func aProcessThatIsNotThereHasNoStart() {
    #expect(ProcessTable.system.startTime(-1) == nil)
  }
}

@Suite(.timeLimit(.minutes(1))) struct SlowReadingGuardTests {
  private static let windows = InventedWindows(folder: "/sample/invented", names: ["Tended proof"], form: .oneName)

  private static func app(_ processID: Int32) -> FrontApp {
    FrontApp(
      processID: processID, bundleID: "dev.example.editor", name: "Editor", declaresWebAddresses: false,
      manifestParent: nil, startAddress: nil)
  }

  private let processes = FakeProcesses([42: 100])
  private let guardian: ReadingGuard
  private let slow = SlowReads()

  init() {
    guardian = ReadingGuard(processes: processes.table)
    guardian.enter(42, startedAt: 100, showing: Self.windows)
  }

  @Test func aProcessThatEndsWhileItsReadingWaitsGivesSkipped() async {
    let guardian = guardian
    let slow = slow
    let reading = Task { await guardian.reading(at: 5, of: Self.app(42)) { await slow.read($0) } }
    await slow.untilStarted(1)
    processes.start(42, at: 200)
    await slow.letGoOfNext()
    let kept = await reading.value
    #expect(kept.timed == TimedReading(at: 5, content: .skipped))
    #expect(!kept.showedOther)
  }

  @Test func aProcessThatAnotherReadingMarkedAsShowingOtherWindowsIsNotRead() async {
    let guardian = guardian
    let slow = slow
    let waiting = Task { await guardian.reading(at: 5, of: Self.app(42)) { await slow.read($0) } }
    await slow.untilStarted(1)
    let other = await guardian.reading(at: 6, of: Self.app(42)) { app in
      TakenReading(
        reading: WindowReading(
          app: app.bundleID, appName: nil, webAddressApps: [], declaresWebAddresses: false, manifestParent: nil,
          startAddress: nil, title: "Private diary", document: nil, documentKind: nil, tab: nil),
        failure: nil)
    }
    #expect(other.showedOther)
    #expect(!guardian.mayRead(42))
    let again = await guardian.reading(at: 7, of: Self.app(42)) { _ in
      Issue.record("It was read")
      return TakenReading(reading: SlowReads.reading(of: Self.app(42)), failure: nil)
    }
    #expect(again.timed == TimedReading(at: 7, content: .skipped))
    await slow.letGoOfNext()
    _ = await waiting.value
  }
}

@Suite struct TabReadingGuardTests {
  private static let chrome = FrontApp(
    processID: 42, bundleID: "com.google.Chrome", name: "Google Chrome", declaresWebAddresses: true,
    manifestParent: nil, startAddress: nil)

  private let guardian = ReadingGuard(processes: FakeProcesses([42: 100]).table)

  init() {
    guardian.enter(
      42, startedAt: 100,
      showing: InventedWindows(folder: "/sample", names: [], form: .oneName, pages: ProofPages.all))
  }

  private func kept(_ tab: TabAnswer) async -> GuardedReading {
    await guardian.reading(at: 5, of: Self.chrome) { app in
      TakenReading(
        reading: WindowReading(
          app: app.bundleID, appName: app.name, webAddressApps: [], declaresWebAddresses: true, manifestParent: nil,
          startAddress: nil, title: nil, document: nil, documentKind: nil, tab: tab),
        failure: nil)
    }
  }

  @Test func aMixedTabIsNotKeptAndTheProcessMayStillBeRead() async {
    let mixed = await kept(.tab(address: ProofPages.start.address, title: ProofPages.first.titles[0]))
    #expect(mixed.timed.content == .skipped)
    #expect(mixed.partEnd == .mixedTab)
    #expect(guardian.mayRead(42))
  }

  @Test func afterATabThatIsNotOfTheProofTheProcessIsNotRead() async {
    let other = await kept(.tab(address: "https://one.example/", title: "Sample"))
    #expect(other.timed.content == .skipped)
    #expect(other.partEnd == .showedOther)
    #expect(!guardian.mayRead(42))
  }

  @Test func ofThePageOfAccessibilityModesOnlyThatItShowsIsKept() async {
    let modes = await kept(.tab(address: "chrome://accessibility/", title: "Accessibility Internals"))
    #expect(modes.showsAccessibilityModes)
    #expect(modes.timed.content == .skipped)
    #expect(modes.partEnd == nil)
    #expect(await !kept(.tab(address: "chrome://newtab/", title: nil)).showsAccessibilityModes)
  }

  @Test func anEmptyPageOfChromeIsSkippedAndTheNextPageIsKept() async {
    let empty = await kept(.tab(address: "chrome://newtab/", title: "New Tab"))
    #expect(empty.timed.content == .skipped)
    #expect(empty.partEnd == nil)
    for tab in [TabAnswer.tab(address: ProofPages.start.address, title: nil), .privateWindow, .unreadable(.failed)] {
      guard case .reading(let reading) = await kept(tab).timed.content else {
        Issue.record("It was skipped")
        return
      }
      #expect(reading.tab == tab)
    }
  }
}
