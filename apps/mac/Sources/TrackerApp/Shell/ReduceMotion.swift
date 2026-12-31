import AppKit

@MainActor
protocol ReduceMotion: AnyObject {
  var isOn: Bool { get }
  func onChange(_ changed: @escaping @MainActor () -> Void)
}

final class SystemReduceMotion: ReduceMotion {
  var isOn: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

  func onChange(_ changed: @escaping @MainActor () -> Void) {
    NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
    ) { _ in MainActor.assumeIsolated(changed) }
  }
}
