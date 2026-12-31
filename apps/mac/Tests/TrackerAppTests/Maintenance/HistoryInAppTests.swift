import AppKit
import SwiftUI
import Testing
import TrackerCollect
import TrackerCore

@testable import TrackerApp

private final class HeldImporter: HistoryImporting {
  let subscriptions = SharedValue(0)
  private let listener = SharedValue<AsyncStream<ImportProgress?>.Continuation?>(nil)

  var progress: ImportProgress? { nil }

  var updates: AsyncStream<ImportProgress?> {
    subscriptions.update { $0 += 1 }
    let (updates, listener) = AsyncStream.makeStream(of: ImportProgress?.self, bufferingPolicy: .bufferingNewest(1))
    self.listener.value = listener
    return updates
  }

  func send(_ progress: ImportProgress?) { listener.value?.yield(progress) }
  func start(range: TimeRange) async -> Bool { true }
  func stop() async {}
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct HistoryInAppTests {
  private static let record = ImportRecord(range: TimeRange(start: 0, end: 86_400_000), sessionIDs: ["ses_a"])
  private static let listing = RunningImport(label: "Listing sessions", timeLeft: nil, done: 0, total: nil)

  private func finished() -> ImportProgress {
    .sample(
      .finished(
        ImportSummary(
          range: TimeRange(start: 0, end: 86_400_000), sessionsStored: 2, observationsStored: 9, skipped: [:]),
        at: MaintenanceBench.lateOn15January2026))
  }

  private func host(_ app: AppModel) -> KeyWindow {
    KeyWindow(NSHostingController(rootView: RecordingPane(model: app)), size: CGSize(width: 480, height: 260))
  }

  @Test func aPaneBuiltAgainShowsTheProgressItKnewBeforeTheImporterSpeaks() async {
    let importer = HeldImporter()
    let bench = MaintenanceBench(importer: importer)
    let app = bench.app()
    await app.start()
    guard let history = app.history else {
      Issue.record("The app does not keep a history")
      return
    }
    app.settings.pane = .recording
    let first = host(app)
    await until { importer.subscriptions.value == 1 }
    importer.send(.sample(done: 2, total: 5))
    await until { shownShare(in: first) == 0.4 }
    first.contentViewController = nil

    let second = host(app)
    await until { importer.subscriptions.value == 2 }
    await until { shownShare(in: second) == 0.4 }
    #expect(shownShare(in: second) == 0.4)
    #expect(app.history === history)

    second.contentViewController = nil
    await app.stop()
  }

  @Test func aPaneBuiltAgainHasTheLastImportWhileItsReadIsHeld() async {
    let bench = MaintenanceBench()
    bench.imports.records.value = .success([Self.record])
    let app = bench.app()
    await app.start()
    guard let history = app.history else {
      Issue.record("The app does not keep a history")
      return
    }
    app.settings.pane = .recording
    let first = host(app)
    await until { history.last != nil }
    let result = history.last?.result
    first.contentViewController = nil

    bench.imports.secondReadIsHeld.value = true
    let second = host(app)
    await until { bench.imports.reads.value == 2 && bench.importer.streamsGiven == 2 }
    #expect(app.history === history)
    #expect(result != nil && history.last?.result == result)

    bench.imports.secondReadIsHeld.value = false
    second.contentViewController = nil
    await app.stop()
  }

  @Test func aFollowingThatStartsAgainCannotImportBeforeItsFirstUpdate() async {
    let importer = HeldImporter()
    let bench = MaintenanceBench(importer: importer)
    let following = Task { await bench.history.follow() }
    await until { importer.subscriptions.value == 1 }
    importer.send(nil)
    await until { bench.history.canImport }
    following.cancel()
    await following.value

    let again = Task { await bench.history.follow() }
    await until { importer.subscriptions.value == 2 }
    #expect(!bench.history.canImport)
    bench.history.askForDays()
    #expect(bench.history.days == nil)

    importer.send(nil)
    await until { bench.history.canImport }
    again.cancel()
    await again.value
  }

  @Test func anImportTheImporterHasNotAnsweredIsStillListingWhenThePaneIsBuiltAgain() async {
    let bench = MaintenanceBench()
    let app = bench.app()
    await app.start()
    guard let history = app.history else {
      Issue.record("The app does not keep a history")
      return
    }
    app.settings.pane = .recording
    let first = host(app)
    await until { history.canImport }
    history.askForDays()
    let starting = Task { await history.confirmDays() }
    await until { history.running == Self.listing }
    first.contentViewController = nil

    let subscribed = bench.importer.streamsGiven
    let second = host(app)
    await until { bench.importer.streamsGiven > subscribed }
    #expect(app.history === history)
    #expect(history.running == Self.listing)

    second.contentViewController = nil
    starting.cancel()
    await starting.value
    await app.stop()
  }

  @Test func aStartWhileAnotherRunsReachesTheImporterAndIsRefused() async {
    let bench = MaintenanceBench()
    bench.importer.refusesAfterFirstStart.value = true
    let app = bench.app()
    await app.start()
    guard let history = app.history else {
      Issue.record("The app does not keep a history")
      return
    }
    app.settings.pane = .recording
    let window = host(app)
    let following = Task { await bench.history.follow() }
    await until { history.canImport && bench.history.canImport }

    history.askForDays()
    let first = Task { await history.confirmDays() }
    await until { history.running == Self.listing }
    bench.history.askForDays()
    let second = Task { await bench.history.confirmDays() }
    await until { bench.importer.refusals == 1 }
    await until { bench.history.canImport }

    #expect(bench.importer.calls.count == 2)
    #expect(bench.history.running == nil && bench.history.canImport)
    #expect(history.running == Self.listing && !history.canImport)

    second.cancel()
    await second.value
    first.cancel()
    await first.value
    following.cancel()
    await following.value
    window.contentViewController = nil
    await app.stop()
  }
}
