import AppKit

@MainActor
enum SettingsWindow {
  private static let identifier = NSUserInterfaceItemIdentifier("com_apple_SwiftUI_Settings_window")

  /// macOS keeps the place of the window in the preferences of the user.
  static func bringForward(remembersPlace: Bool) async {
    await NSWindow.bringForward(identifier) { if !remembersPlace { $0.setFrameAutosaveName("") } }
  }
}
