import AppKit
import SwiftUI
import TrackerApp

@main
enum TrackerMain {
  @MainActor static func main() {
    switch Launch.attempt {
    case .failure(.notAbsolute(let value)):
      refuse("TRACKER_SANDBOX is not an absolute path", "The app did not start. The value is “\(value)”.")
    case .success(let launch) where launch.isSecondCopy:
      refuse("\(launch.name) is already running", "Look for its clock in the menu bar.")
    case .success: MenuBarApp.main()
    }
  }

  @MainActor private static func refuse(_ reason: String, _ explanation: String) -> Never {
    FileHandle.standardError.write(Data("\(reason).\n".utf8))
    let alert = NSAlert()
    alert.messageText = reason
    alert.informativeText = explanation
    // Before this, VoiceOver cannot reach the alert.
    NSApplication.shared.finishLaunching()
    NSApplication.shared.activate()
    alert.runModal()
    exit(1)
  }
}

private struct MenuBarApp: App {
  @NSApplicationDelegateAdaptor private var delegate: AppDelegate

  var body: some Scene {
    AppScenes(model: delegate.model, quit: AppDelegate.requestQuit)
  }
}
