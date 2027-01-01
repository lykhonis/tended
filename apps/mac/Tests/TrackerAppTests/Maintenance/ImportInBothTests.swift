import AppKit
import SwiftUI
import Testing
import TrackerCollect
import TrackerCore

@testable import TrackerApp

@MainActor @Suite(.oneKeyboard, .timeLimit(.minutes(1))) struct ImportInBothTests {
  enum Press: CaseIterable { case inThePane, inThePopover, inBoth }

  private let isHeld = SharedValue(true)

  private func whileBothAreSeen(
    _ end: InventedEnd, _ steps: (CountingImporter, AppModel, HistoryImportModel, ImportLineModel) async throws -> Void
  ) async throws {
    let importer = CountingImporter(
      InventedImport(
        end: end, now: { MaintenanceBench.lateOn15January2026 },
        wait: { [isHeld] _ in while isHeld.value { try await Task.sleep(for: .milliseconds(2)) } }))
    let bench = MaintenanceBench(importer: importer)
    let app = bench.app()
    await app.start()
    let line = try #require(app.importLine)
    let following = [Task { await bench.history.follow() }, Task { await line.follow() }]
    await until { bench.history.canImport }

    bench.history.askForDays()
    let confirmed = Task { await bench.history.confirmDays() }
    await until { bench.history.running != nil && line.block?.stage == .listing }
    #expect(bench.history.running?.label == line.block?.label && line.block?.label == "Listing sessions")
    isHeld.value = false
    await until { bench.history.running == nil && line.block?.action != nil }

    try await steps(importer, app, bench.history, line)

    confirmed.cancel()
    for task in following { task.cancel() }
    await app.stop()
  }

  @Test(arguments: Press.allCases) func aFailureIsTriedAgainOnce(press: Press) async throws {
    try await whileBothAreSeen(.failed) { importer, _, pane, line in
      #expect(pane.failure != nil && line.block?.action == .tryAgain)
      isHeld.value = true
      let presses = (0..<2).flatMap { _ in
        [
          press == .inThePopover ? nil : Task { await pane.tryAgain() },
          press == .inThePane ? nil : Task { await line.tryAgain() },
        ].compactMap(\.self)
      }
      await until { pane.running != nil && line.block?.stage == .listing }
      try await Task.sleep(for: .milliseconds(30))
      #expect(pane.failure == nil && !pane.canImport)
      let started = importer.started.value
      #expect(started.count == 2 && started.first == started.last)
      for press in presses { press.cancel() }
    }
  }

  @Test func anEndIsToldOnceWhenBothAreSeen() async {
    let bench = MaintenanceBench()
    let line = ImportLineModel(importer: bench.importer, ends: bench.ends)
    bench.importer.progress = .sample(.listing)
    let following = Task { await line.follow() }
    await bench.whileSeen {
      await until { line.block != nil }
      bench.importer.progress = .sample(.failed(.storeFailed, at: 1))
      await until { bench.history.failure != nil && line.block?.action == .tryAgain }
      #expect(bench.announced.value == ["The import did not finish"])
    }
    following.cancel()
    await following.value
  }

  @Test func showInThePopoverOpensThePane() async throws {
    try await whileBothAreSeen(.finished) { importer, app, pane, line in
      #expect(line.block?.action == .show && pane.failure == nil && pane.canImport)
      #expect(app.settings.pane == .general)
      let window = KeyWindow(NSHostingController(rootView: PopoverView(model: app, quit: {})))
      NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
      try await Task.sleep(for: .milliseconds(200))
      if window.firstResponder === window { window.makeFirstResponder(window.contentView) }
      window.selectNextKeyView(nil)
      try await Task.sleep(for: .milliseconds(100))
      let space = try #require(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
          context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49))
      window.sendEvent(space)
      await until { app.settings.pane == .recording }
      #expect(app.settings.pane == .recording && line.block == nil)
      #expect(importer.started.value.count == 1)
    }
  }
}

private struct CountingImporter: HistoryImporting {
  let started = SharedValue<[TimeRange]>([])
  private let importer: InventedImport

  init(_ importer: InventedImport) { self.importer = importer }

  var progress: ImportProgress? { get async { await importer.progress } }
  var updates: AsyncStream<ImportProgress?> { get async { await importer.updates } }

  func start(range: TimeRange) async -> Bool {
    let isStarted = await importer.start(range: range)
    if isStarted { started.update { $0.append(range) } }
    return isStarted
  }

  func stop() async { await importer.stop() }
}
