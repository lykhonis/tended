import Foundation
import SwiftUI
import Testing
import TrackerCollect
import TrackerCore

@testable import TrackerApp

@MainActor @Suite(.timeLimit(.minutes(1))) struct ImportLineModelTests {
  private let importer = FakeHistoryImporter()
  private let givesUp = SharedValue(false)
  private let model: ImportLineModel

  private static let sessions = (1...4).map {
    ImportedSession(title: "Sample session \($0)", createdAt: 1_768_521_000_000 + Int64($0) * 86_400_000)
  }

  init() {
    model = ImportLineModel(
      importer: importer, time: LocalTime(locale: Locale(identifier: "en_GB"), timeZone: .gmt),
      untilGivingUp: { [givesUp] in while !givesUp.value { try await Task.sleep(for: .milliseconds(5)) } })
  }

  private func finished(_ count: Int = 1240, at: Int64 = 1) -> ImportProgress {
    let summary = ImportSummary(
      range: TimeRange(start: 0, end: 1), sessionsStored: count, observationsStored: 0, skipped: [:])
    return .sample(.finished(summary, at: at), done: count, total: count)
  }

  private func failed(at: Int64 = 1) -> ImportProgress { .sample(.failed(.opencodeFailed, at: at), done: 3, total: 9) }

  private func whileOpen(_ steps: () async -> Void) async {
    let following = Task { await model.follow() }
    await steps()
    model.popoverClosed()
    following.cancel()
    await following.value
  }

  private func show(_ progress: ImportProgress?) async {
    importer.progress = progress
    await until { model.progress == progress }
    #expect(model.progress == progress)
  }

  @Test func withoutAProgressThereIsNoBlock() async {
    #expect(model.block == nil)
    await whileOpen {
      await show(.sample(.listing))
      #expect(model.block != nil)
      await show(nil)
      #expect(model.block == nil)
    }
  }

  @Test func whileListingThereIsAHeadlineAndNoCount() async throws {
    await whileOpen { await show(.sample(.listing)) }
    let block = try #require(model.block)
    #expect(block.headline == "Importing your history")
    #expect(block.count == nil && block.timeLeft == nil && block.action == nil && block.lines.isEmpty)
    #expect(block.stage == .listing)
  }

  @Test func whileReadingItTellsTheCountTheTimeLeftAndTheSessionsNewestFirst() async throws {
    let untitled = ImportedSession(title: " ", createdAt: Self.sessions[0].createdAt)
    let progress = ImportProgress.sample(
      done: 312, total: 1240, recent: [Self.sessions[2], untitled, Self.sessions[1]], secondsLeft: 180)
    await whileOpen { await show(progress) }
    let block = try #require(model.block)
    let words = ImportWords(progress, locale: Locale(identifier: "en_GB"))
    #expect(block.count == words.count && block.count == "312 of 1,240 sessions")
    #expect(block.timeLeft == words.timeLeft && block.timeLeft == "About 3 min left")
    #expect(block.lines.map(\.title) == ["Sample session 3", "Untitled session", "Sample session 2"])
    #expect(block.lines.map(\.day) == ["18 Jan 2026", "16 Jan 2026", "17 Jan 2026"])
    #expect(block.stage == .reading && block.part == 312.0 / 1240)
  }

  @Test func anImportOfNoSessionsHasNoPart() async throws {
    await whileOpen { await show(.sample(done: 0, total: 0)) }
    #expect(try #require(model.block).part == 0)
  }

  @Test func aLineKeepsItsIdentityWhenANewOneComes() async throws {
    let twin = Self.sessions[1]
    await whileOpen {
      await show(.sample(done: 3, total: 9, recent: [twin, twin, Self.sessions[0]]))
      let before = model.block?.lines.map(\.id) ?? []
      #expect(Set(before).count == 3)
      await show(.sample(done: 4, total: 9, recent: [Self.sessions[3], twin, twin]))
      let after = model.block?.lines.map(\.id) ?? []
      #expect(after.dropFirst() == before.prefix(2) && after.count == 3)
      #expect(!before.contains(after[0]))
    }
  }

  @Test func twoUntitledSessionsOfOneMomentAreTwoLines() async {
    let untitled = [nil, " "].map { ImportedSession(title: $0, createdAt: 0) }
    await whileOpen { await show(.sample(done: 2, total: 9, recent: untitled)) }
    #expect(Set(model.block?.lines.map(\.id) ?? []).count == 2)
  }

  @Test func aFollowerThatWasCancelledTakesNothingMore() async {
    await whileOpen { await show(.sample(done: 1, total: 60)) }
    let closed = Task { await model.follow() }
    await until { model.progress == importer.progress }
    try? await Task.sleep(for: .milliseconds(30))
    importer.progress = .sample(done: 2, total: 60)
    closed.cancel()
    model.popoverClosed()
    await closed.value
    #expect(model.progress == .sample(done: 1, total: 60))
    await whileOpen {
      await until { model.progress == importer.progress }
      #expect(model.block?.count == "2 of 60 sessions" && !model.isSettled)
    }
  }

  @Test func theViewFollowsOnlyWhileItIsSeen() async {
    let shown = NSHostingController(rootView: SeenBlock(model: model, isSeen: true))
    let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    importer.progress = finished()
    window.contentViewController = shown
    window.layoutIfNeeded()
    await until { model.block?.action == .show }
    #expect(model.block?.action == .show)

    shown.rootView = SeenBlock(model: model, isSeen: false)
    await until { model.block == nil }
    #expect(model.block == nil)
    importer.progress = .sample(done: 5, total: 60)
    try? await Task.sleep(for: .milliseconds(50))
    #expect(model.progress == finished())

    importer.progress = finished()
    shown.rootView = SeenBlock(model: model, isSeen: true)
    try? await Task.sleep(for: .milliseconds(50))
    #expect(model.block == nil)
    await show(.sample(done: 6, total: 60))
    #expect(model.block?.count == "6 of 60 sessions")
  }

  @Test func aModelThatFollowsHalfwayShowsThePresentStateAtOnce() async {
    importer.progress = .sample(done: 40, total: 60)
    await whileOpen {
      await until { model.block != nil }
      #expect(model.block?.count == "40 of 60 sessions")
      #expect(!model.isSettled)
      await show(.sample(done: 41, total: 60))
      #expect(model.isSettled)
    }
  }

  private func height() -> CGFloat {
    NSHostingController(rootView: ImportBlock(model: model, showRecording: {}).frame(width: Look.Session.width))
      .sizeThatFits(in: CGSize(width: Look.Session.width, height: 1000)).height
  }

  @Test func theBlockHasOneHeightAsLongAsItIsSeen() async {
    let running: [ImportProgress] = [
      .sample(.listing), .sample(done: 0, total: 60),
      .sample(done: 1, total: 60, recent: [Self.sessions[0]]),
      .sample(done: 3, total: 60, recent: Array(Self.sessions.prefix(3))),
      .sample(done: 30, total: 60, recent: Array(Self.sessions.prefix(3)), secondsLeft: 60),
    ]
    for end in [finished(), failed()] {
      importer.progress = nil
      await whileOpen {
        var heights: Set<CGFloat> = []
        for progress in running + [end] {
          await show(progress)
          heights.insert(height())
        }
        #expect(heights.count == 1 && heights.allSatisfy { $0 > Look.Session.closedRow })
      }
    }
  }

  @Test func anEndThatIsSeenOnlyAtALaterOpeningIsAsLowAsARow() async throws {
    await whileOpen { await show(.sample(done: 1, total: 60)) }
    let full = height()
    importer.progress = failed()
    await whileOpen {
      await until { model.block?.isLow == true }
      #expect(model.block?.isLow == true && height() < full)
      await show(.sample(.listing))
      #expect(height() == full)
    }
  }

  @Test func aFinishedImportShowsUntilThePopoverClosedWithIt() async {
    await whileOpen {
      await show(finished())
      #expect(model.block?.headline == "1,240 sessions imported")
      #expect(model.block?.action == .show && model.block?.stage == .finished)
    }
    #expect(model.block == nil)
    await whileOpen {
      try? await Task.sleep(for: .milliseconds(30))
      #expect(model.block == nil)
      await show(.sample(.listing))
      await show(finished(at: 2))
      #expect(model.block?.action == .show)
    }
  }

  @Test func aFinishedImportIsGoneAfterShow() async {
    await whileOpen {
      await show(finished())
      model.resultWasShown()
      #expect(model.block == nil)
    }
    await whileOpen {
      try? await Task.sleep(for: .milliseconds(30))
      #expect(model.block == nil)
    }
  }

  @Test func anImportThatEndsWhileThePopoverIsClosedShowsAtTheNextOpening() async {
    await whileOpen { await show(.sample(done: 1, total: 2)) }
    importer.progress = finished()
    await whileOpen {
      await until { model.block?.action == .show }
      #expect(model.block?.headline == "1,240 sessions imported")
    }
    #expect(model.block == nil)
  }

  @Test func closingThePopoverStartsAndStopsNothing() async {
    await whileOpen { await show(.sample(done: 1, total: 2)) }
    await whileOpen { await show(failed()) }
    await whileOpen { await show(finished()) }
    #expect(importer.calls.isEmpty)
  }

  @Test func aFailedImportStaysAndTryAgainStartsItsRange() async {
    await whileOpen { await show(failed()) }
    await whileOpen {
      #expect(model.block?.headline == "The import did not finish")
      #expect(model.block?.action == .tryAgain && model.block?.stage == .failed)
      let pressed = Task { await model.tryAgain() }
      await until { importer.calls.count == 1 }
      #expect(importer.calls == [.start(failed().range)])
      await show(.sample(.listing))
      #expect(model.block?.headline == "Importing your history")
      givesUp.value = true
      await pressed.value
    }
  }

  @Test func aDoubleClickStartsOneImport() async {
    await whileOpen {
      await show(failed())
      let presses = (0..<3).map { _ in Task { await model.tryAgain() } }
      await until { importer.calls.count == 1 }
      try? await Task.sleep(for: .milliseconds(30))
      #expect(importer.calls.count == 1)
      givesUp.value = true
      for press in presses { await press.value }
      #expect(importer.calls.count == 1)
    }
  }

  @Test func afterAnImportThatFailsAtOnceTheButtonStartsAgain() async {
    await whileOpen {
      await show(failed())
      let first = Task { await model.tryAgain() }
      await until { importer.calls.count == 1 }
      await show(failed(at: 2))
      let second = Task { await model.tryAgain() }
      await until { importer.calls.count == 2 }
      #expect(importer.calls.count == 2)
      first.cancel()
      await first.value
      await model.tryAgain()
      #expect(importer.calls.count == 2)
      givesUp.value = true
      await second.value
    }
  }

  @Test func aPressThatIsRefusedLeavesTheButtonWorking() async {
    importer.startResult.value = false
    await whileOpen {
      await show(failed())
      await model.tryAgain()
      await model.tryAgain()
      #expect(importer.calls.count == 2)
    }
  }

  @Test func aStartThatTellsNoProgressLeavesTheButtonWorking() async {
    await whileOpen {
      await show(failed())
      givesUp.value = true
      await model.tryAgain()
      await model.tryAgain()
      #expect(importer.calls.count == 2)
    }
  }

  @Test func whileAnImportRunsTryAgainStartsNone() async {
    await model.tryAgain()
    await whileOpen {
      await show(.sample(.listing))
      await model.tryAgain()
      await show(finished())
      await model.tryAgain()
    }
    #expect(importer.calls.isEmpty)
  }
}

private struct SeenBlock: View {
  let model: ImportLineModel
  let isSeen: Bool

  var body: some View { ImportBlock(model: model, showRecording: {}).environment(\.isSeen, isSeen) }
}
