import AppKit
import SwiftUI
import Testing

@testable import TrackerApp

@MainActor @Suite(.timeLimit(.minutes(1))) struct RecordingLooksTests {
  private struct Counts: Equatable {
    var importsRead: Int
    var skillAsked: Int
    var pluginChecked: Int
    var streams: Int
  }

  private func counts(_ bench: MaintenanceBench) -> Counts {
    Counts(
      importsRead: bench.imports.reads.value, skillAsked: bench.skills.calls.count,
      pluginChecked: bench.health.installer.calls.filter { $0 == .check }.count, streams: bench.importer.streamsGiven)
  }

  private func shownShare(in window: KeyWindow) -> Double? {
    window.descendants(NSProgressIndicator.self).first { !$0.isIndeterminate }.map { $0.doubleValue / $0.maxValue }
  }

  private func settle() async throws { try await Task.sleep(for: .milliseconds(300)) }

  @Test func thePaneLooksOnceWhenShownAndFollowsOneImportWhileShown() async throws {
    let bench = MaintenanceBench(plugin: .notInstalled)
    let app = bench.app()
    await app.start()
    guard case .running(let health) = app.phase else {
      Issue.record("The app does not record")
      return
    }
    await until { !health.isChecking }
    try await settle()
    let started = counts(bench)
    app.settings.pane = .recording
    let window = KeyWindow(
      NSHostingController(rootView: RecordingPane(model: app)), size: CGSize(width: 480, height: 260))
    await until {
      bench.importer.streamsGiven > started.streams && bench.imports.reads.value > started.importsRead
        && bench.skills.calls.count > started.skillAsked
    }
    await until { !health.isChecking }
    try await settle()
    let shown = counts(bench)
    #expect(
      shown
        == Counts(
          importsRead: started.importsRead + 1, skillAsked: started.skillAsked + 1,
          pluginChecked: started.pluginChecked + 1, streams: started.streams + 1))

    bench.importer.progress = .sample(done: 2, total: 5)
    await until { shownShare(in: window) == 0.4 }
    #expect(shownShare(in: window) == 0.4)

    app.settings.pane = .general
    try await settle()
    bench.importer.progress = .sample(done: 3, total: 5)
    try await settle()
    #expect(shownShare(in: window) != 0.6)
    #expect(counts(bench) == shown)

    app.settings.pane = .recording
    await until { shownShare(in: window) == 0.6 }
    await until { !health.isChecking }
    try await settle()
    #expect(shownShare(in: window) == 0.6)
    #expect(
      counts(bench)
        == Counts(
          importsRead: shown.importsRead + 1, skillAsked: shown.skillAsked + 1,
          pluginChecked: shown.pluginChecked + 1, streams: started.streams + 2))

    window.contentViewController = nil
    await app.stop()
  }

  @Test func aPaneShownBeforeTheServicesStartLooksOnceAndFollowsOneImportWhenTheyDo() async throws {
    let bench = MaintenanceBench(plugin: .notInstalled)
    let app = bench.app()
    app.settings.pane = .recording
    bench.importer.progress = .sample(done: 2, total: 5)
    let window = KeyWindow(
      NSHostingController(rootView: RecordingPane(model: app)), size: CGSize(width: 480, height: 260))
    try await settle()
    #expect(counts(bench) == Counts(importsRead: 0, skillAsked: 0, pluginChecked: 0, streams: 0))

    await app.start()
    await until { shownShare(in: window) == 0.4 && !bench.skills.calls.isEmpty }
    try await settle()
    let looked = counts(bench)
    #expect(shownShare(in: window) == 0.4)
    #expect(looked.importsRead == 1)
    #expect(looked.skillAsked == 1)
    #expect(looked.streams == 1)

    window.contentViewController = nil
    await app.stop()
  }
}
