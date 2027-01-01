import AppKit

extension NSWindow {
  /// Puts the window before those of other apps, with the keyboard. An app without a Dock icon is not brought to the
  /// front by opening a window, and a request made while the popover still closes is lost. So this asks again until the
  /// window has the keyboard, for a second at most.
  static func bringForward(
    _ identifier: NSUserInterfaceItemIdentifier, preparing prepare: (NSWindow) -> Void = { _ in }
  ) async {
    for _ in 0..<20 {
      let window = NSApplication.shared.windows.first { $0.identifier == identifier }
      if let window { prepare(window) }
      if let window, window.isKeyWindow, NSRunningApplication.current.isActive { return }
      NSApplication.shared.activate()
      window?.makeKeyAndOrderFront(nil)
      window?.orderFrontRegardless()
      try? await Task.sleep(for: .milliseconds(50))
    }
  }
}
