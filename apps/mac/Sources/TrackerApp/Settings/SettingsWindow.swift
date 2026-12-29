import AppKit

@MainActor
enum SettingsWindow {
  private static let identifier = NSUserInterfaceItemIdentifier("com_apple_SwiftUI_Settings_window")

  /// Puts the window before those of other apps, with the keyboard. An app without a Dock icon is not brought to the
  /// front by opening a window, and a request made while the popover still closes is lost. So this asks again until the
  /// window has the keyboard, for a second at most. macOS keeps the place of the window in the preferences of the user.
  static func bringForward(remembersPlace: Bool) async {
    for _ in 0..<20 {
      let window = NSApplication.shared.windows.first { $0.identifier == identifier }
      if !remembersPlace { window?.setFrameAutosaveName("") }
      if let window, window.isKeyWindow, NSRunningApplication.current.isActive { return }
      NSApplication.shared.activate()
      window?.makeKeyAndOrderFront(nil)
      window?.orderFrontRegardless()
      try? await Task.sleep(for: .milliseconds(50))
    }
  }
}
