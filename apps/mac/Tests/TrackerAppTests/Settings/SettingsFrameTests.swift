import AppKit
import SwiftUI
import Testing
import TrackerCore

@testable import TrackerApp

private struct NoLoginItem: LoginItemService {
  func status() -> LoginItemStatus { .off }
  func register() throws {}
  func unregister() throws {}
  func openSettings() {}
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct SettingsFrameTests {
  private func host(_ app: AppModel) -> KeyWindow {
    KeyWindow(
      NSHostingController(rootView: SettingsView(model: app)),
      size: CGSize(width: SettingsLook.width, height: SettingsLook.height))
  }

  private func rows(of window: KeyWindow) -> NSTableView? { window.descendants(NSTableView.self).first }

  @Test func theWindowHoldsOneSplitViewAndOneRowForEachPane() async {
    let bench = MaintenanceBench()
    let app = bench.app()
    let window = host(app)
    await until { rows(of: window) != nil }
    #expect(window.contentView?.frame.size == CGSize(width: 660, height: 478))
    #expect(window.descendants(NSSplitView.self).count == 1)
    #expect(rows(of: window)?.numberOfRows == SettingsPane.allCases.count)
    window.contentViewController = nil
  }

  private func sidebar(of window: KeyWindow) -> (split: NSSplitView, pane: NSView)? {
    guard let table = rows(of: window) else { return nil }
    var view: NSView = table
    while let parent = view.superview {
      if let split = parent as? NSSplitView { return (split, view) }
      view = parent
    }
    return nil
  }

  private func isCovered(_ window: KeyWindow, atX x: CGFloat, y: CGFloat) -> Bool {
    window.contentView?.hitTest(NSPoint(x: x, y: y)) is SidebarEdgeCover.Cover
  }

  private func pushTheDivider(in window: KeyWindow, to position: CGFloat) throws -> CGFloat {
    let found = try #require(sidebar(of: window))
    found.split.setPosition(position, ofDividerAt: 0)
    window.layoutIfNeeded()
    return found.pane.frame.width
  }

  @Test func theSidebarKeepsItsWidthStaysOpenAndItsPlaceIsNotStored() async throws {
    let app = MaintenanceBench().app()
    let window = host(app)
    await until { sidebar(of: window) != nil }
    #expect(sidebar(of: window)?.pane.frame.width == SettingsLook.sidebarWidth)
    #expect(sidebar(of: window)?.split.autosaveName == nil)

    app.settings.pane = .recording
    await until { rows(of: window)?.selectedRow == 1 }
    #expect(try pushTheDivider(in: window, to: 300) == SettingsLook.sidebarWidth)
    #expect(try pushTheDivider(in: window, to: 0) == SettingsLook.sidebarWidth)

    app.settings.pane = .general
    await until { rows(of: window)?.selectedRow == 0 }
    #expect(try pushTheDivider(in: window, to: 0) == SettingsLook.sidebarWidth)
    #expect(try pushTheDivider(in: window, to: 300) == SettingsLook.sidebarWidth)
    #expect(sidebar(of: window)?.split.autosaveName == nil)
    window.contentViewController = nil
  }

  @Test func thePressAtTheEdgeOfTheSidebarIsTakenByTheCoverAndNothingNextToItIs() async throws {
    let app = MaintenanceBench().app()
    let window = host(app)
    await until { sidebar(of: window) != nil }
    let edge = SettingsLook.sidebarWidth
    for pane in [SettingsPane.general, .recording] {
      app.settings.pane = pane
      await until { rows(of: window)?.selectedRow == SettingsPane.allCases.firstIndex(of: pane) }
      window.layoutIfNeeded()
      for y in [2, 40, 150, 300, 440, 476] as [CGFloat] {
        #expect(isCovered(window, atX: edge, y: y))
        #expect(isCovered(window, atX: edge - 4, y: y))
        #expect(isCovered(window, atX: edge + 4, y: y))
        #expect(!isCovered(window, atX: edge - 12, y: y))
        #expect(!isCovered(window, atX: edge + 12, y: y))
      }
    }
    window.contentViewController = nil
  }

  private func windowWithPane() -> (window: NSWindow, pane: NSView) {
    let split = NSSplitView(frame: CGRect(x: 0, y: 0, width: 660, height: 478))
    let pane = NSView(frame: split.bounds)
    split.addSubview(pane)
    let window = NSWindow(contentRect: split.frame, styleMask: .borderless, backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    window.contentView = split
    return (window, pane)
  }

  private func widthConstraints(of pane: NSView) -> [NSLayoutConstraint] {
    pane.constraints.filter { $0.isActive && $0.firstAttribute == .width && $0.constant == SettingsLook.sidebarWidth }
  }

  @Test func anAnchorMovedToAnotherWindowHoldsTheWidthThereAndLeavesNoConstraintBehind() {
    let first = windowWithPane()
    let second = windowWithPane()
    let anchor = SidebarWidth.Anchor(width: SettingsLook.sidebarWidth)
    first.pane.addSubview(anchor)
    #expect(widthConstraints(of: first.pane).count == 1)

    anchor.removeFromSuperview()
    second.pane.addSubview(anchor)
    #expect(widthConstraints(of: first.pane).isEmpty)
    #expect(widthConstraints(of: second.pane).count == 1)
  }

  @Test func theCoverIsNoAccessibilityElement() {
    #expect(!SidebarEdgeCover.Cover().isAccessibilityElement())
  }

  @Test func theChosenRowFollowsThePaneAndChoosingARowSetsIt() async throws {
    let bench = MaintenanceBench()
    let app = bench.app()
    let window = host(app)
    await until { rows(of: window) != nil }
    let table = try #require(rows(of: window))
    await until { table.selectedRow == 0 }

    app.settings.pane = .recording
    await until { table.selectedRow == 1 }
    #expect(table.selectedRow == 1)

    table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
    await until { app.settings.pane == .general }
    #expect(app.settings.pane == .general)
    window.contentViewController = nil
  }

  @Test func theWindowOpensOnThePaneThatWasStored() async throws {
    let preferences = MemoryPreferences()
    preferences.store("recording", for: .settingsPane)
    let app = AppModel(
      name: "Tended Dev", paths: AppPaths(bundleName: "Tended Dev", homeDirectory: "/Users/sample"),
      build: BuildMode(isDebug: true, isInSandbox: true),
      login: LoginItemModel(service: NoLoginItem(), isAvailable: false), preferences: preferences,
      menuBar: MenuBarFakes(reducesMotion: true).parts, wakes: AsyncStream { _ in }, now: { 0 },
      open: { throw SampleError("no services") })
    let window = host(app)
    await until { rows(of: window) != nil }
    let table = try #require(rows(of: window))
    await until { table.selectedRow == 1 }
    #expect(app.settings.pane == .recording)
    window.contentViewController = nil
  }

  @Test func aPaneThatIsNotChosenIsNotBuiltAndDoesNotLookOrFollow() async throws {
    let bench = MaintenanceBench(plugin: .notInstalled)
    let app = bench.app()
    await app.start()
    guard case .running(let health) = app.phase else {
      Issue.record("The app does not record")
      return
    }
    await until { !health.isChecking }
    app.settings.pane = .general
    let window = host(app)
    await until { rows(of: window) != nil }
    let table = try #require(rows(of: window))
    await until { table.selectedRow == 0 }
    let reads = bench.imports.reads.value
    let streams = bench.importer.streamsGiven

    bench.importer.progress = .sample(done: 2, total: 5)
    await until { window.descendants(NSProgressIndicator.self).allSatisfy { $0.isIndeterminate } }
    #expect(shownShare(in: window) == nil)
    #expect(bench.imports.reads.value == reads)
    #expect(bench.importer.streamsGiven == streams)

    app.settings.pane = .recording
    await until {
      shownShare(in: window) == 0.4 && bench.imports.reads.value > reads && bench.importer.streamsGiven > streams
    }
    #expect(shownShare(in: window) == 0.4)
    #expect(bench.imports.reads.value == reads + 1)
    #expect(bench.importer.streamsGiven == streams + 1)

    app.settings.pane = .general
    await until { shownShare(in: window) == nil }
    bench.importer.progress = .sample(done: 3, total: 5)
    await until { window.descendants(NSProgressIndicator.self).allSatisfy { $0.isIndeterminate } }
    #expect(shownShare(in: window) == nil)
    #expect(bench.imports.reads.value == reads + 1)

    window.contentViewController = nil
    await app.stop()
  }
}
