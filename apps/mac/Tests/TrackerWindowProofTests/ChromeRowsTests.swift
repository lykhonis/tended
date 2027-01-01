import Dispatch
import Foundation
import Synchronization
import Testing
import TrackerCore
import TrackerTestSupport

@testable import TrackerCollect
@testable import TrackerWindowProof

@Suite(.timeLimit(.minutes(3))) struct ChromeRowsTests {
  private static let rows: [ProofRow] = [.tabByAccessibility, .tabByAppleEvents, .privateWindow, .changeInBrowser]

  private let folder: TemporaryFolder

  init() throws {
    folder = try TemporaryFolder(prefix: "chrome-rows")
  }

  private func desk(
    faults: Set<FakeDesk.Fault> = [], chrome: Set<FakeChrome.Fault> = [], slowReads: Set<Int> = [],
    wrongReads: [Int: ProofPage] = [:], slowChanges: Int = 0
  ) -> FakeDesk {
    FakeDesk(
      invented: "\(folder.path)/invented", faults: faults,
      chrome: FakeChrome(faults: chrome, slowReads: slowReads, wrongReads: wrongReads, slowChanges: slowChanges))
  }

  private func run(
    _ rows: [ProofRow], on desk: FakeDesk, pages: FakePages = FakePages(),
    tabReader: (@Sendable (TabRoute) -> any TabReading)? = nil
  ) async throws -> [ProofRow: (result: String, seen: String)] {
    let bundle = SignedBundle(
      build: "b1", identifier: "dev.example.proof", certificate: Certificate(name: "Sample Signing", hash: "AA11"))
    let arguments = ProofArguments(
      rows: Set(rows), isDry: false, minutes: 1, output: folder.path, results: "\(folder.path)/results.md",
      bundle: bundle)
    let system = FakeSystem(allowedAfter: 0, desk: desk, pages: pages, tabReader: tabReader)
    try await ProofRun(arguments: arguments, system: system.system).run()
    #expect(!desk.acted.contains(FakeDesk.ownersApp))
    #expect(!desk.read.contains(FakeDesk.ownersApp))
    let results = try folder.text("results.md")
    for word in ["Tended proof", "diary", "/", "localhost", "tended-proof"] { #expect(!results.contains(word)) }
    var found: [ProofRow: (result: String, seen: String)] = [:]
    for line in results.split(separator: "\n") where line.hasPrefix("| ") {
      let cells = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
      if let row = Int(cells[0]).flatMap(ProofRow.init) { found[row] = (cells[2], cells[3]) }
    }
    return found
  }

  private func run(_ row: ProofRow, on desk: FakeDesk) async throws -> (result: String, seen: String) {
    let results = try await run([row], on: desk)
    return try #require(results[row])
  }

  private func recordings() throws -> [String] {
    try folder.entries().filter { $0.hasSuffix(".jsonl") }
  }

  @Test(
    arguments: [
      (.tabByAccessibility, ["5-chrome-accessibility"]), (.tabByAppleEvents, ["6-chrome-apple-events"]),
      (.privateWindow, ["7-chrome-accessibility", "7-chrome-apple-events"]),
      (.changeInBrowser, ["9-chrome-accessibility", "9-chrome-apple-events"]),
    ] as [(ProofRow, [String])])
  func aRowThatSeesWhatItExpectsIsRecordedAndLeavesNothing(row: ProofRow, recordings: [String]) async throws {
    let desk = self.desk()
    let pages = FakePages()
    let results = try await run([row], on: desk, pages: pages)
    let (result, seen) = try #require(results[row])
    #expect(result == (row == .tabByAccessibility ? "skipped" : "passed"), "\(seen)")
    #expect(desk.running.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: desk.invented))
    #expect(try self.recordings() == recordings.map { "recordings/\($0).jsonl" })
    #expect(pages.calls == ["start", "stop"])
    #expect(try !folder.entries().contains("started-apps.json"))
  }

  @Test func theOwnerLooksAtThePageThatTheProofOpensLast() async throws {
    let desk = self.desk()
    let start = desk.now
    let (result, seen) = try await run(.tabByAccessibility, on: desk)
    #expect(result == "skipped")
    #expect(seen.contains("Accessibility reader (passed)"))
    #expect(seen.contains("(skipped): The owner looks at the page"))
    #expect(desk.now - start > 60_000)
    guard case .load("chrome://accessibility/", _, _) = desk.chrome.commands.last else {
      Issue.record("Another command was the last")
      return
    }
    #expect(try !folder.text("recordings/5-chrome-accessibility.jsonl").contains("chrome://"))
  }

  @Test(arguments: rows, [FakeChrome.Fault.isRefused, .isNotAnswered])
  func withoutTheAutomationPermissionTheRowIsSkipped(row: ProofRow, fault: FakeChrome.Fault) async throws {
    let desk = self.desk(chrome: [fault])
    let (result, seen) = try await run(row, on: desk)
    #expect(result == "skipped")
    #expect(seen.contains("Automation"))
    #expect(desk.chrome.reads == 0)
    #expect(desk.chrome.commands.isEmpty)
    #expect(desk.running.isEmpty)
  }

  @Test(arguments: [
    FakeDesk.Fault.hasNoLock, .hasTheLockOfASecondChrome, .hasTheLockOfTheOwnersApp, .hasTheLockOfAnotherApp,
  ])
  func aChromeWhoseLockNamesAnotherIsAskedToQuitAndNeitherReadNorDriven(fault: FakeDesk.Fault) async throws {
    let desk = self.desk(faults: [fault, .quitsSlowly])
    let start = desk.now
    let (_, seen) = try await run(.tabByAppleEvents, on: desk)
    #expect(seen.contains("(skipped): A Chrome of the proof was started and not read"))
    #expect(desk.now - start > 10_000 || fault != .hasNoLock)
    #expect(desk.chrome.reads == 0)
    #expect(desk.chrome.commands.isEmpty)
    #expect(desk.acted == (fault == .hasTheLockOfASecondChrome ? [1, FakeDesk.secondApp] : [1]))
    #expect(desk.running == (fault == .hasTheLockOfAnotherApp ? [FakeDesk.secondApp] : []))
  }

  @Test func aChromeThatIsNotReadIsRememberedWhileItIsOpen() async throws {
    let desk = self.desk(faults: [.hasTheLockOfASecondChrome, .staysOpen])
    let (result, seen) = try await run(.tabByAppleEvents, on: desk)
    #expect(result == "failed")
    #expect(seen.contains("left open"))
    let kept = try ProofFolder(path: folder.path).startedApps()
    #expect(kept.map(\.processID) == [1, FakeDesk.secondApp])
    #expect(Set(kept.map(\.folder)).count == 1)
  }

  @Test func aChromeThatRanBeforeIsLeftAlone() async throws {
    let desk = self.desk(faults: [.givesTheOwnersApp])
    let (result, seen) = try await run(.tabByAppleEvents, on: desk)
    #expect(result == "failed")
    #expect(seen.contains("ran before"))
    #expect(desk.acted.isEmpty)
    #expect(try !folder.entries().contains("started-apps.json"))
  }

  @Test func aRunThatIsStoppedBeforeTheLockIsCheckedAsksItsChromeToQuit() async throws {
    let desk = self.desk(faults: [.hasNoLock])
    let running = Task { try await run(.tabByAppleEvents, on: desk) }
    while desk.started == 0, !Task.isCancelled { await Task.yield() }
    running.cancel()
    _ = try await running.value
    #expect(desk.acted == [1])
    #expect(desk.running.isEmpty)
    #expect(desk.chrome.reads == 0)
  }

  @Test func theProfileStaysWhileItsChromeRunsAndIsNamed() async throws {
    let desk = self.desk(faults: [.staysOpen])
    let (_, seen) = try await run(.tabByAppleEvents, on: desk)
    let row = try #require(FileManager.default.contentsOfDirectory(atPath: desk.invented).first)
    let profile = "\(desk.invented)/\(row)/chrome-1/profile"
    #expect(FileManager.default.fileExists(atPath: profile))
    #expect(seen.contains("The folder \(row) stays"))

    _ = try await run([.editor], on: desk)
    #expect(FileManager.default.fileExists(atPath: profile))
    #expect(try folder.text("results.md").contains("Still open from an earlier run: Google Chrome (folder \(row))"))

    for processID in desk.running { desk.close(processID) }
    _ = try await run([.terminal], on: desk)
    #expect(!FileManager.default.fileExists(atPath: desk.invented))
  }

  @Test(arguments: rows)
  func aTabWithTheTitleOfAnotherPageHasWordsOfItsOwn(row: ProofRow) async throws {
    let desk = self.desk(chrome: [.mixesTitles])
    let (result, seen) = try await run(row, on: desk)
    #expect(result == "failed")
    #expect(seen.contains("A tab had the address of one page and the title of another"))
    #expect(!seen.contains("not the proof's"))
    #expect(desk.chrome.commands.isEmpty)
    #expect(desk.running.isEmpty)
  }

  @Test(arguments: rows)
  func aPageThatIsNotOfTheProofEndsThePart(row: ProofRow) async throws {
    let desk = self.desk(chrome: [.showsAnotherPage])
    let (result, seen) = try await run(row, on: desk)
    #expect(result == "failed")
    #expect(seen.contains("not the proof's"))
    #expect(desk.chrome.reads == desk.started)
    #expect(desk.chrome.commands.isEmpty)
    for name in try recordings() { #expect(try !folder.text(name).contains("example")) }
  }

  @Test(
    arguments: [
      (.tabByAccessibility, .readsNothing, "not seen, and the last reading got no usable answer"),
      (.tabByAppleEvents, .takesNoCommand, "-1708"),
      (.tabByAppleEvents, .isSlow, "not under 200 ms"),
      (.privateWindow, .takesAPrivateWindowForANormalOne, "A row held a private or an excluded page"),
      (.privateWindow, .showsThePageBefore, "after the load of an excluded page was not withheld"),
      (.changeInBrowser, .tellsNothing, "only seen by looking"), (.changeInBrowser, .keepsItsAddress, "not seen"),
    ] as [(ProofRow, FakeChrome.Fault, String)])
  func whatIsWrongFailsTheRowAndIsNamed(row: ProofRow, fault: FakeChrome.Fault, words: String) async throws {
    let (result, seen) = try await run(row, on: desk(chrome: [fault]))
    #expect(result == "failed")
    #expect(seen.contains(words), "\(seen)")
  }

  @Test(
    arguments: [
      (.privateWindow, .raisesOnlyTwice, "Switch 3 of 50: not seen"),
      (.privateWindow, .loadsOnlyThreeTimes, "Load 4 of 50: not seen"),
      (.tabByAppleEvents, .readsNoTitles, "A new window: not seen"),
      (.privateWindow, .readsNoTitles, "Switch 1 of 50: not seen"),
      (.changeInBrowser, .readsNoTitlesAfterAChangeOfTab, "The title after a change of tab: not seen"),
      (.changeInBrowser, .staysOnOneTitle, "The title did not change"),
      (.privateWindow, .showsThePrivatePageBeforeASwitch, "A row held a private or an excluded page"),
      (.privateWindow, .takesAPrivateWindowForANormalOneLater, "A row held a private or an excluded page"),
      (.tabByAppleEvents, .namesNoErrorBesideAClosedWindow, "an error that the reader cannot name"),
      (.tabByAppleEvents, .closesNothing, "The window behind one that closed: not seen"),
      (
        .tabByAppleEvents, .showsAThirdWindowAfterAClosing,
        "The window behind one that closed: a reading gave a page that was neither"
      ),
      (.tabByAccessibility, .showsAThirdWindowAfterAChange, "neither the one before nor the one after"),
      (.tabByAppleEvents, .showsAThirdWindowAfterAChange, "neither the one before nor the one after"),
      (.privateWindow, .showsAThirdWindowAfterAChange, "Load 2 of 50: a reading gave a page that was neither"),
      (.changeInBrowser, .showsAThirdWindowAfterAChange, "neither the one before nor the one after"),
      (.privateWindow, .showsTheWindowBeforeASwitchOnce, "after a switch to a private window was not withheld"),
      (.changeInBrowser, .tellsNoTitles, "No change of title was told"),
    ] as [(ProofRow, FakeChrome.Fault, String)])
  func whatDidNotHappenNeverPasses(row: ProofRow, fault: FakeChrome.Fault, words: String) async throws {
    let (result, seen) = try await run(row, on: desk(chrome: [fault]))
    #expect(result == "failed")
    #expect(seen.contains(words), "\(seen)")
  }

  @Test(arguments: [
    FakeDesk.Fault.endsWhileThePageStands, .ownerComesWhileThePageStands, .ownerComesForAMomentWhileThePageStands,
  ])
  func aPageThatDoesNotStandForItsMinuteIsNotMeasured(fault: FakeDesk.Fault) async throws {
    let (result, seen) = try await run(.changeInBrowser, on: desk(faults: [fault]))
    #expect(result == "failed")
    #expect(seen.contains("did not stay in front for the minute"), "\(seen)")
  }

  @Test(
    arguments: [
      ([.endsWhileThePageStands], [], "The page was opened and did not stay in front for the minute"),
      ([.ownerComesForAMomentWhileThePageStands], [], "The page was opened and did not stay in front for the minute"),
      ([], [.opensNoAccessibilityPage], "The page was not opened. Chrome's page: not seen"),
    ] as [(Set<FakeDesk.Fault>, Set<FakeChrome.Fault>, String)])
  func thePageThatTheOwnerDidNotSeeIsSaid(
    faults: Set<FakeDesk.Fault>, chrome: Set<FakeChrome.Fault>, words: String
  ) async throws {
    let (result, seen) = try await run(.tabByAccessibility, on: desk(faults: faults, chrome: chrome))
    #expect(result == "skipped")
    #expect(seen.contains("(skipped): \(words)"), "\(seen)")
    #expect(!seen.contains("The owner looks at the page"))
  }

  @Test func theTitleThatChromeGivesAPageWithoutOneIsReadOnceItHasLoaded() async throws {
    let desk = self.desk(chrome: [.givesTheAddressAsTitle])
    let (result, seen) = try await run(.privateWindow, on: desk)
    #expect(result == "passed", "\(seen)")
    #expect(seen.contains("A page without a title had a part of its address as its title"))
    #expect(try folder.text("recordings/7-chrome-apple-events.jsonl").contains(ProofPages.queryMark))
    #expect(try !folder.text("recordings/7-chrome-accessibility.jsonl").contains("\"title\":\"allowed"))
  }

  @Test func whatWasNotTriedIsNamed() async throws {
    let (_, met) = try await run(.tabByAppleEvents, on: desk(chrome: [.losesAClosedWindow, .readsInNoTime]))
    #expect(met.contains("10 readings met a window that closed and named the error"))
    #expect(met.contains("Not tried: a window without tabs"))
    let (_, unmet) = try await run(.tabByAppleEvents, on: desk(chrome: [.readsInNoTime]))
    #expect(unmet.contains("Not tried: a window without tabs, and a reading that meets a window that closes"))
  }

  @Test func aSlowReadingOfTheOwnersPageIsSaidToBeSlow() async throws {
    let (_, opened) = try await run(.tabByAccessibility, on: desk(chrome: [.isSlowOnThePageOfModes]))
    #expect(opened.contains("(skipped): Whether the page was opened could not be read in time"), "\(opened)")
    let clean = self.desk()
    _ = try await run(.tabByAccessibility, on: clean)
    let last = clean.chrome.reads
    let (_, onceSlow) = try await run(.tabByAccessibility, on: desk(slowReads: [last]))
    #expect(onceSlow.contains("The owner looks at the page"), "\(onceSlow)")
    let (_, stood) = try await run(.tabByAccessibility, on: desk(slowReads: Set(last...last + 10)))
    #expect(stood.contains("Whether it stayed in front for the minute could not be read in time"), "\(stood)")
  }

  @Test func aSlowLastReadingDoesNotHideWhatTheOthersSaw() async throws {
    let clean = desk(chrome: [.opensNoAccessibilityPage])
    _ = try await run(.tabByAccessibility, on: clean)
    let last = clean.chrome.reads
    let desk = desk(chrome: [.opensNoAccessibilityPage], slowReads: Set(last - 10...last))
    let (_, seen) = try await run(.tabByAccessibility, on: desk)
    #expect(seen.contains("The page was not opened. Chrome's page: not seen"), "\(seen)")
  }

  @Test(arguments: rows) func anotherPageInTheLastReadingIsNeverPassed(row: ProofRow) async throws {
    let clean = desk()
    _ = try await run(row, on: clean)
    let (result, seen) = try await run(row, on: desk(wrongReads: [clean.chrome.reads: ProofPages.excluded]))
    #expect(result == (row == .tabByAccessibility ? "skipped" : "failed"), "\(seen)")
    #expect(row != .tabByAccessibility || seen.contains("The page was opened and did not stay"), "\(seen)")
  }

  @Test func aLeakThatNoChangeMetFailsThePart() async throws {
    let desk = self.desk(wrongReads: [3: ProofPages.hidden])
    let system = FakeSystem(allowedAfter: 0, desk: desk).system
    let files = ProofFiles(path: try PrivateFile.makeNewFolder(below: desk.invented))
    let list = ProofFolder(path: folder.path)
    let watch = FrontWatch(
      windows: desk, tabs: [system.tabReader(.accessibility, {})], guardian: desk.guardian, now: system.now,
      read: Sight.read)
    let stage = Stage(
      files: files, folder: list, system: system, watch: watch,
      startedApps: StartedApps(list: list, processes: desk.processes.table, invented: desk.invented))
    let finding = try await ChromeSession.run(on: stage, reading: .accessibility) { session in
      while desk.chrome.reads < 3 { await session.stage.watch.look() }
      return .passed("Sample")
    }
    await watch.stopFollowing()
    #expect(finding.outcome == .failed)
    #expect(finding.seen == "A row held a private or an excluded page")
  }

  @Test func aWrongPageBesideTheOwnersPageFailsTheRow() async throws {
    let (result, seen) = try await run(
      .tabByAccessibility, on: desk(chrome: [.showsAThirdWindowBesideThePageOfModes]))
    #expect(result == "failed")
    #expect(seen.contains("neither the one before nor the one after"), "\(seen)")
  }

  private func kinds(_ commands: some Sequence<ChromeCommand>) -> [String] {
    commands.map { command in
      switch command {
      case .makeWindow(let mode): "\(mode)"
      case .makeTab(_, let address), .load(let address, _, _): String(address.split(separator: "/").last ?? "")
      case .show: "show"
      case .closeWindow: "close"
      }
    }
  }

  @Test func theRowsMakeEachOfTheirChanges() async throws {
    let follow = ["normal", "first", "second", "show", "slow", "incognito", "hidden", "close", "excluded", "show"]
    let byAccessibility = desk()
    _ = try await run(.tabByAccessibility, on: byAccessibility)
    #expect(kinds(byAccessibility.chrome.commands) == follow + ["normal", "start", "accessibility"])

    let byAppleEvents = desk()
    _ = try await run(.tabByAppleEvents, on: byAppleEvents)
    let closings = Array(repeating: ["normal", "first", "close"], count: 10).flatMap(\.self)
    #expect(kinds(byAppleEvents.chrome.commands) == follow + closings)

    let changes = desk()
    _ = try await run(.changeInBrowser, on: changes)
    let loads = ["start", "first", "start", "first", "same", "changing"]
    let ofOneReader = ["normal", "first", "second"] + Array(repeating: "show", count: 10) + loads
    #expect(kinds(changes.chrome.commands) == ofOneReader + ofOneReader)

    let hidden = desk()
    _ = try await run(.privateWindow, on: hidden)
    let turns = (0..<25).flatMap { [["excluded", "slow", "excluded"][$0 % 3], ["first", "slow", "second"][$0 % 3]] }
    let untitled = String(ProofPages.untitled.address.split(separator: "/").last ?? "")
    let ofOne = ["incognito", "hidden", "close", "normal", "first"] + turns + [untitled, "excluded"]
    #expect(kinds(hidden.chrome.commands) == ofOne + ofOne)
    #expect(hidden.chrome.raises == 50)
  }

  @Test func aPrivateRowWithoutAChangeInsideAReadingIsNotPassed() async throws {
    let (result, seen) = try await run(.privateWindow, on: desk(chrome: [.readsInNoTime]))
    #expect(result == "skipped", "\(seen)")
    #expect(seen.components(separatedBy: "0 of 100 changes fell inside a reading").count == 3, "\(seen)")
  }

  @Test func theChangesInsideAReadingAreCounted() async throws {
    let (_, seen) = try await run(.privateWindow, on: desk())
    let counts = seen.matches(of: /(\d+) of 100 changes fell inside a reading/).compactMap { Int($0.output.1) }
    #expect(counts.count == 2 && counts.allSatisfy { $0 > 0 && $0 < 100 }, "\(seen)")
    let (_, failed) = try await run(.privateWindow, on: desk(chrome: [.raisesOnlyTwice]))
    #expect(failed.contains("changes fell inside a reading"), "\(failed)")
  }

  @Test(arguments: rows, [2, 5, 9, 14, 20, 30, 45, 60, 80, 110, 150, 196, 235])
  func aSlowReadingAtAnyPlaceFailsNoRow(row: ProofRow, place: Int) async throws {
    let desk = self.desk(slowReads: [place])
    let (result, seen) = try await run(row, on: desk)
    #expect(result == (row == .tabByAccessibility ? "skipped" : "passed"), "\(seen)")
    #expect(!seen.contains("failed)"), "\(seen)")
    #expect(
      desk.chrome.reads < place || seen.contains(/\b1 of \d+ (other )?readings (in that minute )?ran out of time/),
      "\(seen)")
    #expect(row != .tabByAccessibility || seen.contains("The owner looks at the page"), "\(seen)")
  }

  @Test(arguments: rows) func aReaderThatIsAlwaysSlowIsSaidToBeSlow(row: ProofRow) async throws {
    let (result, seen) = try await run(row, on: desk(slowReads: Set(1...100_000)))
    #expect(result == "failed")
    #expect(seen.contains("The first page: could not be read in time; nothing of the page was held"), "\(seen)")
  }

  @Test(arguments: [(ProofRow.tabByAppleEvents, 100), (.tabByAccessibility, 50)])
  func moreSlowReadingsThanTheShareFailTheRow(row: ProofRow, last: Int) async throws {
    let (result, seen) = try await run(row, on: desk(slowReads: Set(stride(from: 4, through: last, by: 4))))
    #expect(result == "failed")
    #expect(
      seen.contains(/\d+ of \d+ (other )?readings (in that minute )?ran out of time, and at most \d+ may/), "\(seen)")
  }

  @Test(arguments: [(1, "passed"), (2, "failed"), (14, "failed")])
  func atMostOneOfTheChangesMayBeReadLater(slow: Int, expected: String) async throws {
    let (result, seen) = try await run(.changeInBrowser, on: desk(faults: [.tellsFiveTimesASecond], slowChanges: slow))
    #expect(result == expected, "\(seen)")
    #expect(seen.components(separatedBy: "\(14 - slow) of 14 changes were told and read").count == 3, "\(seen)")
    #expect(seen.contains("at most 1 may be") == (expected == "failed"), "\(seen)")
  }

  @Test func theMinuteOfTheChangingTitleHasAShareOfItsOwn() async throws {
    let clean = self.desk(faults: [.tellsFiveTimesASecond])
    let (_, seen) = try await run(.changeInBrowser, on: clean)
    let inMinute = try #require(
      seen.matches(of: /0 of (\d+) readings in that minute/).compactMap { Int($0.output.1) }.last)
    #expect(!seen.contains("0 of 0 other readings"), "\(seen)")
    let most = inMinute * 5 / 100
    for (slow, expected) in [(most, "passed"), (most + 1, "failed")] {
      let places = Set((1...slow).map { clean.chrome.reads - 10 * $0 })
      let (result, seen) = try await run(
        .changeInBrowser, on: desk(faults: [.tellsFiveTimesASecond], slowReads: places))
      #expect(result == expected, "\(seen)")
      #expect(seen.contains("\(slow) of \(inMinute) readings in that minute ran out of time"), "\(seen)")
    }
  }

  @Test(arguments: [ProofRow.tabByAccessibility, .tabByAppleEvents])
  func slowChangesAreNotWeighedAgainstReadingsOfAnotherStep(row: ProofRow) async throws {
    let (result, seen) = try await run(row, on: desk(chrome: [.tellsOfThePageOfModes], slowChanges: 4))
    #expect(result == "failed", "\(seen)")
    #expect(seen.contains(/4 of \d+ readings ran out of time, and at most 1 may/), "\(seen)")
  }

  @Test(arguments: rows) func aPrivatePageReadWhileChromeQuitsFailsTheRow(row: ProofRow) async throws {
    let desk = self.desk(
      faults: [.quitsSlowly, .staysInFrontWhileItQuits], chrome: [.showsThePrivatePageWhileItQuits])
    let (result, seen) = try await run(row, on: desk)
    #expect(try recordings().allSatisfy { try folder.text($0).contains(ProofPages.privateHost) })
    #expect(result == "failed", "\(seen)")
    #expect(seen.contains("A row held a private or an excluded page"), "\(seen)")
    #expect(!seen.contains("no row held"), "\(seen)")
    #expect(row != .privateWindow || seen.contains("of 100 changes fell inside a reading"), "\(seen)")
  }

  @Test func aSwitchThatStaysTooSlowToReadIsNoLeak() async throws {
    let (result, seen) = try await run(.privateWindow, on: desk(slowReads: Set(30...60)))
    #expect(result == "failed")
    #expect(seen.contains("could not be read in time; nothing of the page was held"), "\(seen)")
    for word in ["was not withheld", "A row held"] { #expect(!seen.contains(word), "\(seen)") }
  }

  @Test func theMeasuredReadingsMayHoldFiveSlowOnes() async throws {
    let clean = self.desk()
    _ = try await run(.tabByAppleEvents, on: clean)
    let last = clean.chrome.reads
    for (count, result) in [(5, "passed"), (6, "failed")] {
      let slow = Set((0..<count).map { last - 60 + 5 * $0 })
      let found = try await run(.tabByAppleEvents, on: desk(slowReads: slow))
      #expect(found.result == result, "\(found.seen)")
      #expect(found.seen.contains("\(count) of 100 readings"), "\(found.seen)")
      #expect(found.seen.contains("and at most 5 may") == (count == 6), "\(found.seen)")
    }
    let wrong = try await run(.tabByAppleEvents, on: desk(wrongReads: [last - 30: ProofPages.first]))
    #expect(wrong.result == "failed")
    #expect(wrong.seen.contains("A tab that did not change was not read"), "\(wrong.seen)")
  }

  @Test(arguments: ["not json", "{}", "[1]", nil], ["held-folders.json", "started-apps.json"])
  func aDamagedListIsNamedWithWhatToDo(content: String?, name: String) async throws {
    let path = "\(folder.path)/\(name)"
    if let content {
      try Data(content.utf8).write(to: URL(filePath: path))
    } else {
      try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false)
    }
    let desk = self.desk()
    let (result, seen) = try await run(.tabByAppleEvents, on: desk)
    #expect(result == "failed")
    #expect(seen.contains("\(name), beside the results, is damaged. Delete it and run again"), "\(seen)")
    #expect(try folder.text("results.md").components(separatedBy: "\(name), beside the results").count == 3)
    #expect(desk.started == 0)
    #expect(FileManager.default.fileExists(atPath: path))
  }

  @Test func aFolderThatCannotBeRemovedIsNamedAndRemovedLater() async throws {
    let desk = self.desk(faults: [.leavesAFolderThatCannotBeRemoved])
    let (result, seen) = try await run(.tabByAppleEvents, on: desk)
    let row = try #require(FileManager.default.contentsOfDirectory(atPath: desk.invented).first)
    let kept = "\(desk.invented)/\(row)/chrome-1/profile/kept"
    #expect(result == "failed")
    #expect(seen.contains("The folder \(row) could not be removed"), "\(seen)")
    _ = try await run(.terminal, on: desk)
    #expect(try folder.text("results.md").contains("Not removed after an earlier run: folder \(row)"))
    #expect(try !folder.text("results.md").contains("Still open"))
    chmod(kept, 0o700)
    _ = try await run(.terminal, on: desk)
    #expect(try !folder.text("results.md").contains("Not removed"))
    #expect(!FileManager.default.fileExists(atPath: desk.invented))
    #expect(try !folder.entries().contains { ["held-folders.json", "started-apps.json"].contains($0) })
  }

  @Test func changesAreFollowedAgainWhenTheOwnerAnswersLate() async throws {
    let (result, seen) = try await run(.changeInBrowser, on: desk(chrome: [.isAnsweredLate]))
    #expect(result == "passed", "\(seen)")
  }

  @Test(
    arguments: [
      (.reportsAnErrorAndLeavesAChrome, "failed", "Sample refusal"),
      (.endsAndLeavesAChrome, "skipped", "A Chrome of the proof was started and not read, because it had ended"),
    ] as [(FakeDesk.Fault, String, String)])
  func aChromeThatTheLockNamesAfterAFailedStartIsAskedToQuit(
    fault: FakeDesk.Fault, outcome: String, words: String
  ) async throws {
    let desk = self.desk(faults: [fault])
    let (result, seen) = try await run(.tabByAppleEvents, on: desk)
    #expect(result == outcome)
    #expect(seen.contains(words))
    #expect(desk.acted == [FakeDesk.secondApp])
    #expect(desk.running.isEmpty)
    #expect(desk.chrome.reads == 0 && desk.chrome.commands.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: desk.invented))
  }

  @Test(arguments: [FakeDesk.Fault.staysOpen, .hasTheLockOfAnotherApp])
  func aFolderThatOnlyItsLockKeepsIsNamedByThisRunAndTheNext(fault: FakeDesk.Fault) async throws {
    let desk = self.desk(faults: [.reportsAnErrorAndLeavesAChrome, fault])
    let (_, seen) = try await run(.tabByAppleEvents, on: desk)
    let row = try #require(FileManager.default.contentsOfDirectory(atPath: desk.invented).first)
    #expect(seen.contains("The folder \(row) stays while Google Chrome uses it"), "\(seen)")
    #expect(seen.contains("Google Chrome was asked to quit and was left open") == (fault == .staysOpen))
    #expect(desk.acted == (fault == .staysOpen ? [FakeDesk.secondApp] : []))

    _ = try await run(.terminal, on: desk)
    #expect(try folder.text("results.md").contains("Still open from an earlier run: Google Chrome (folder \(row))"))
    desk.close(FakeDesk.secondApp)
    _ = try await run(.terminal, on: desk)
    #expect(try !folder.text("results.md").contains("Still open"))
    #expect(!FileManager.default.fileExists(atPath: desk.invented))
  }

  @Test func theReaderByAccessibilitySaysWhatItCannotTell() async throws {
    let limits = "It reads no title, and it knows the mode only of an English Chrome with one profile"
    for row in [ProofRow.tabByAccessibility, .privateWindow] {
      let (_, seen) = try await run(row, on: desk())
      #expect(seen.components(separatedBy: limits).count == 2)
      #expect(seen.components(separatedBy: "A page without a title").count == (row == .privateWindow ? 2 : 1))
    }
    #expect(try await !run(.tabByAppleEvents, on: desk()).seen.contains(limits))
  }

  @Test func aReaderWhoseRowFailedIsNotRunAgain() async throws {
    let desk = self.desk(chrome: [.readsNothingByAccessibility])
    let results = try await run([.tabByAccessibility, .tabByAppleEvents, .privateWindow], on: desk)
    #expect(results[.tabByAccessibility]?.result == "failed")
    #expect(results[.privateWindow]?.result == "passed")
    #expect(results[.privateWindow]?.seen.contains("Apple Events reader") == true)
    #expect(results[.privateWindow]?.seen.contains("Accessibility reader") == false)
  }

  @Test func withoutAReaderThatIsLeftNothingIsStarted() async throws {
    let desk = self.desk(chrome: [.readsNothing])
    let results = try await run(Self.rows, on: desk)
    #expect(results[.privateWindow]?.result == "skipped")
    #expect(results[.changeInBrowser]?.seen.contains("No reader is left") == true)
    #expect(desk.started == 2)
  }

  @Test func aRunThatIsStoppedBetweenTwoReadersStartsNoSecondChromeAndFailsTheRow() async throws {
    let desk = self.desk()
    let running = Task {
      try await run(
        [.privateWindow], on: desk,
        tabReader: { route in
          if route == .appleEvents { withUnsafeCurrentTask { $0?.cancel() } }
          return FakeTabReader(route: route, desk: desk, onLate: {})
        })
    }
    let results = try await running.value
    #expect(desk.started == 1)
    #expect(results[.privateWindow]?.result == "failed")
    #expect(results[.privateWindow]?.seen.contains("The run was stopped") == true)
  }

  @Test func aPortInUseFailsTheRowAndStartsNothing() async throws {
    let desk = self.desk()
    let pages = FakePages(answer: .failed("Port 47613 is in use"))
    let results = try await run([.tabByAppleEvents], on: desk, pages: pages)
    #expect(results[.tabByAppleEvents]?.result == "failed")
    #expect(results[.tabByAppleEvents]?.seen.contains("Port 47613 is in use") == true)
    #expect(desk.started == 0)
  }

  @Test func theWebAppIsNotBuiltYet() async throws {
    let desk = self.desk()
    #expect(try await run(.webApp, on: desk) == ("skipped", "Not built yet"))
    #expect(desk.started == 0)
  }

  @Test(arguments: [false, true])
  func aRequestThatNeverEndsHoldsUpNeitherThePartNorAStoppedRun(isStopped: Bool) async throws {
    let desk = self.desk()
    let gate = DispatchSemaphore(value: 0)
    let start = ContinuousClock.now
    let limits = Mutex<[@Sendable () -> Void]?>([])
    let (asked, continuation) = AsyncStream.makeStream(of: Void.self)
    let sender = AppleEventSender(
      requests: ProcessRequests(
        mayRead: desk.guardian.mayRead, now: { start },
        after: { _, passLimit in
          let isHeld = limits.withLock { limits in
            limits?.append(passLimit)
            return limits != nil
          }
          if !isHeld { passLimit() }
        }),
      deliver: { _, _, _ in
        continuation.finish()
        gate.wait()
        gate.signal()
        return .failure(.late)
      })
    let running = Task {
      try await run([.tabByAppleEvents], on: desk, tabReader: { _ in ChromeTabReader(sender: sender) })
    }
    for await _ in asked {}
    if isStopped { running.cancel() }
    let held = limits.withLock { limits in
      defer { limits = nil }
      return limits ?? []
    }
    for passLimit in held { passLimit() }
    let results = try await withTaskCancellationHandler {
      try await running.value
    } onCancel: {
      gate.signal()
    }
    #expect(results[.tabByAppleEvents]?.result == "failed")
    #expect(results[.tabByAppleEvents]?.seen.contains("The run was stopped") == isStopped)
    #expect(desk.running.isEmpty)
    gate.signal()
  }
}
