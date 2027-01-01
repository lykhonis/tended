import AppKit
import SwiftUI

extension EnvironmentValues {
  @Entry var isSeen = true
  /// Goes up at the first time in an opening that the window becomes key.
  @Entry var openingsWithKey = 0
}

extension View {
  func whileSeen(
    opened: @escaping () -> Void, closed: @escaping () -> Void, everyHalfMinute: @escaping () async -> Void
  ) -> some View {
    modifier(WhileSeen(opened: opened, closed: closed, everyHalfMinute: everyHalfMinute))
  }
}

// Held here and not in the popover, or each opening would draw all of it again.
private struct WhileSeen: ViewModifier {
  let opened: () -> Void
  let closed: () -> Void
  let everyHalfMinute: () async -> Void
  @State private var isSeen = true
  @State private var openingsWithKey = 0
  @State private var awaitsKey = true

  func body(content: Content) -> some View {
    content
      .environment(\.isSeen, isSeen)
      .environment(\.openingsWithKey, openingsWithKey)
      .transaction { if !isSeen { $0.disablesAnimations = true } }
      .background { WindowSight(changed: change) }
      .onWindowKey(becameKey)
      .onAppear { change(true) }
      .onDisappear { change(false) }
      .task(id: isSeen) {
        while isSeen, (try? await Task.sleep(for: .seconds(30))) != nil { await everyHalfMinute() }
      }
  }

  private func change(_ isSeen: Bool) {
    self.isSeen = isSeen
    if !isSeen { awaitsKey = true }
    if isSeen { opened() } else { closed() }
  }

  private func becameKey() {
    guard awaitsKey else { return }
    awaitsKey = false
    openingsWithKey += 1
  }
}

struct WindowSight: NSViewRepresentable {
  let changed: (Bool) -> Void

  func makeNSView(context: Context) -> SightView { SightView() }
  func updateNSView(_ view: SightView, context: Context) { view.changed = changed }
}

final class SightView: NSView {
  var changed: (Bool) -> Void = { _ in }

  override func viewWillMove(toWindow newWindow: NSWindow?) {
    super.viewWillMove(toWindow: newWindow)
    let name = NSWindow.didChangeOcclusionStateNotification
    let center = NotificationCenter.default
    if let window { center.removeObserver(self, name: name, object: window) }
    if let newWindow { center.addObserver(self, selector: #selector(sightChanged), name: name, object: newWindow) }
  }

  @objc private func sightChanged() {
    guard let window else { return }
    let isVisible = window.occlusionState.contains(.visible)
    // Tab does not find what SwiftUI added while the window was closed.
    if isVisible { window.recalculateKeyViewLoop() }
    changed(isVisible)
  }
}

struct EveryFullSecond: TimelineSchedule {
  let isSeen: Bool

  func entries(from start: Date, mode: TimelineScheduleMode) -> some Sequence<Date> {
    let first = Date(timeIntervalSinceReferenceDate: start.timeIntervalSinceReferenceDate.rounded(.down))
    return sequence(first: first) { isSeen ? $0.addingTimeInterval(1) : nil }
  }
}
