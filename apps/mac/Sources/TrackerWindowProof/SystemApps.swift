import AppKit
import ApplicationServices
import Synchronization
import TrackerCollect

final class SystemApps: AppControl {
  private let running = Mutex<[Int32: NSRunningApplication]>([:])

  func isInstalled(_ app: ProofApp) -> Bool { location(of: app) != nil }

  private func location(of app: ProofApp) -> URL? {
    NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier)
  }

  func start(_ launch: AppLaunch) async -> Result<Int32, StartFailure> {
    guard let location = location(of: launch.app) else { return .failure(.notInstalled) }
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.createsNewApplicationInstance = true
    configuration.allowsRunningApplicationSubstitution = false
    configuration.addsToRecentItems = false
    configuration.promptsUserIfNeeded = false
    configuration.arguments = launch.arguments
    configuration.environment = launch.environment
    let documents = launch.documents.map { URL(filePath: $0) }
    do {
      let app =
        documents.isEmpty
        ? try await NSWorkspace.shared.openApplication(at: location, configuration: configuration)
        : try await NSWorkspace.shared.open(documents, withApplicationAt: location, configuration: configuration)
      running.withLock { $0[app.processIdentifier] = app }
      return .success(app.processIdentifier)
    } catch {
      return .failure(.reported(error.domainAndCode))
    }
  }

  func bringToFront(_ processID: Int32) -> Bool {
    AccessibilityElement.app(processID: processID).switchOn(kAXFrontmostAttribute)
  }

  func raiseOtherWindow(_ processID: Int32) -> Bool {
    let app = AccessibilityElement.app(processID: processID)
    guard let focused = try? app.child(kAXFocusedWindowAttribute),
      let other = try? app.children(kAXWindowsAttribute).first(where: { !$0.isSame(as: focused) })
    else { return false }
    return other.switchOn(kAXMainAttribute) && other.perform(kAXRaiseAction)
  }

  func bundleIdentifier(of processID: Int32) -> String? {
    NSRunningApplication(processIdentifier: processID)?.bundleIdentifier
  }

  func askToQuit(_ processID: Int32) {
    let started = running.withLock { $0.removeValue(forKey: processID) }
    _ = (started ?? NSRunningApplication(processIdentifier: processID))?.terminate()
  }
}
