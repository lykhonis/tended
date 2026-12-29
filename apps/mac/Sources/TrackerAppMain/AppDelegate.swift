import AppKit
import TrackerApp

/// Starts the recording with the app, and lets the app end only when the recording has stopped cleanly.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  let model = Launch.current.model()
  private var signals: QuitSignals?

  func applicationWillFinishLaunching(_ notification: Notification) { model.appearance.apply() }

  func applicationDidFinishLaunching(_ notification: Notification) {
    signals = QuitSignals(onSignal: Self.requestQuit)
    Task { await model.start() }
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    Task {
      await model.stop()
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }

  /// While the app waits for its end, only the run loop goes on. Asked from the main queue, it would wait for ever.
  static func requestQuit() {
    RunLoop.main.perform { MainActor.assumeIsolated { NSApplication.shared.terminate(nil) } }
  }
}
