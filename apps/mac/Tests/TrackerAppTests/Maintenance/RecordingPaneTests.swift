import AppKit
import SwiftUI
import Testing
import TrackerSetup

@testable import TrackerApp

@MainActor @Suite(.timeLimit(.minutes(1))) struct RecordingPaneTests {
  private func whileOpen(_ bench: MaintenanceBench, _ steps: (NSScrollView) async throws -> Void) async throws {
    let app = bench.app()
    await app.start()
    app.settings.pane = .recording
    let size = CGSize(width: Look.Settings.width, height: Look.Settings.height)
    let window = KeyWindow(
      NSHostingController(
        rootView: RecordingPane(model: app, withoutMotion: true).frame(width: size.width, height: size.height)),
      size: size)
    try await Task.sleep(for: .milliseconds(300))
    try await steps(try #require(window.descendants(NSScrollView.self).first))
    window.contentViewController = nil
    await app.stop()
  }

  private func offset(_ scroll: NSScrollView) -> CGFloat {
    scroll.contentView.bounds.minY + scroll.contentInsets.top
  }

  @Test func aFailureThatArrivesBelowTheEdgeIsScrolledTo() async throws {
    let bench = MaintenanceBench(plugin: .notInstalled)
    bench.importer.progress = .sample(done: 1, total: 5)
    try await whileOpen(bench) { scroll in
      #expect(offset(scroll) == 0)
      bench.importer.progress = .sample(.failed(.opencodeFailed, at: 5))
      await until { offset(scroll) > 0 }
      #expect(offset(scroll) > 0)
    }
  }

  @Test func aFailureThatWasThereBeforeLeavesThePaneAtItsTop() async throws {
    let bench = MaintenanceBench(plugin: .notInstalled)
    bench.importer.progress = .sample(.failed(.opencodeFailed, at: 5))
    try await whileOpen(bench) { scroll in
      try await Task.sleep(for: .milliseconds(200))
      #expect(offset(scroll) == 0)
    }
  }

  @Test func theErrorOfAnInstallIsStillShownInANewPane() async throws {
    let bench = MaintenanceBench(plugin: .notInstalled)
    let app = bench.app()
    await app.start()
    app.settings.pane = .recording
    let skill = try #require(app.skill)

    func height() async throws -> CGFloat {
      let window = KeyWindow(NSHostingController(rootView: RecordingPane(model: app).frame(width: 480, height: 260)))
      try await Task.sleep(for: .milliseconds(300))
      let height = try #require(window.descendants(NSScrollView.self).first?.documentView).frame.height
      window.contentViewController = nil
      return height
    }

    let before = try await height()
    await skill.look()
    await skill.prepareInstall()
    bench.health.installer.set { $0.install = .failure(InstallError.busy) }
    await skill.confirmInstall()
    #expect(skill.banner != nil)
    #expect(try await height() > before)
    await app.stop()
  }

  @Test func withoutMotionTheListingHasNoBarAndTheSameHeight() {
    let listing = RunningImport(label: "Listing sessions", timeLeft: nil, done: 0, total: nil)
    let shown = [true, false].map { RunningImportView(running: listing, reduceMotion: $0).frame(width: 400) }
    let heights = shown.map {
      NSHostingController(rootView: $0).sizeThatFits(in: CGSize(width: 400, height: 400)).height
    }
    #expect(heights[0] == heights[1] && heights[0] > 0)
    let windows = shown.map { KeyWindow(NSHostingController(rootView: $0)) }
    #expect(windows.map { $0.descendants(NSProgressIndicator.self).contains { $0.isIndeterminate } } == [false, true])
  }
}
