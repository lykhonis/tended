import AppKit
import ApplicationServices
import Synchronization
import TrackerCore

protocol AppInFront {
  var processIdentifier: Int32 { get }
  var bundleIdentifier: String? { get }
  var localizedName: String? { get }
  var bundleURL: URL? { get }
}

extension NSRunningApplication: AppInFront {}

public final class SystemWindows: WindowSystem {
  private struct ReadManifest {
    let processID: Int32
    let bundle: URL
    let manifest: AppManifest
  }

  private let mayRead: @Sendable (_ processID: Int32) -> Bool
  private let isTrusted: @Sendable (_ prompt: Bool) -> Bool
  private let appInFront: @Sendable () -> (any AppInFront)?
  private let hasAsked = Atomic(false)
  private let latestManifest = Mutex<ReadManifest?>(nil)

  public convenience init(mayRead: @escaping @Sendable (_ processID: Int32) -> Bool = { _ in true }) {
    self.init(
      mayRead: mayRead, isTrusted: AccessibilityTrust.isTrusted,
      appInFront: { NSWorkspace.shared.frontmostApplication })
  }

  init(
    mayRead: @escaping @Sendable (_ processID: Int32) -> Bool,
    isTrusted: @escaping @Sendable (_ prompt: Bool) -> Bool,
    appInFront: @escaping @Sendable () -> (any AppInFront)?
  ) {
    self.mayRead = mayRead
    self.isTrusted = isTrusted
    self.appInFront = appInFront
  }

  public func changes() -> AsyncStream<Void> {
    let (changes, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    let follower = WindowFollower(
      observes: mayRead, retryDelay: .milliseconds(500), onChange: { continuation.yield() },
      observe: AppWindowObserver.init)
    let task = Task { await follower.follow(Self.appsInFront()) }
    continuation.onTermination = { _ in task.cancel() }
    return changes
  }

  private static func appsInFront() -> AsyncStream<Int32> {
    let (apps, continuation) = AsyncStream.makeStream(of: Int32.self, bufferingPolicy: .bufferingNewest(1))
    let center = NSWorkspace.shared.notificationCenter
    // The observer is given back by `removeObserver` below and used by nothing else.
    nonisolated(unsafe) let observer = center.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil
    ) { notification in
      let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
      if let app { continuation.yield(app.processIdentifier) }
    }
    continuation.onTermination = { _ in center.removeObserver(observer) }
    if let app = NSWorkspace.shared.frontmostApplication { continuation.yield(app.processIdentifier) }
    return apps
  }

  public func frontApp() -> FrontApp? {
    guard let app = appInFront(), mayRead(app.processIdentifier) else { return nil }
    let manifest = manifest(of: app)
    return FrontApp(
      processID: app.processIdentifier, bundleID: app.bundleIdentifier, name: app.localizedName,
      declaresWebAddresses: manifest.declaresWebAddresses, manifestParent: manifest.parent,
      startAddress: manifest.startAddress)
  }

  private func manifest(of app: any AppInFront) -> AppManifest {
    guard let bundle = app.bundleURL else { return .unreadable }
    return latestManifest.withLock { latest in
      if let latest, latest.processID == app.processIdentifier, latest.bundle == bundle { return latest.manifest }
      let manifest = AppManifest.read(from: bundle)
      latest = ReadManifest(processID: app.processIdentifier, bundle: bundle, manifest: manifest)
      return manifest
    }
  }

  public func webAddressApps() -> [String] {
    guard let address = URL(string: "https://example.com") else { return [] }
    let apps = NSWorkspace.shared.urlsForApplications(toOpen: address)
    return apps.compactMap { Bundle(url: $0)?.bundleIdentifier }
  }

  public func window(of app: FrontApp) throws(WindowReadFailure) -> WindowFacts {
    guard isAllowed() else { throw .noPermission }
    let element = AccessibilityElement.app(processID: app.processID)
    guard let window = try element.child(kAXFocusedWindowAttribute) else {
      return WindowFacts(title: nil, document: nil, documentKind: nil)
    }
    let title = try window.text(kAXTitleAttribute)
    let document = try window.text(kAXDocumentAttribute).flatMap(WindowDocument.path)
    return WindowFacts(title: title, document: document, documentKind: document.flatMap(WindowDocument.kind))
  }

  private func isAllowed() -> Bool {
    if isTrusted(false) { return true }
    let isFirst = !hasAsked.exchange(true, ordering: .relaxed)
    return isFirst && isTrusted(true)
  }
}
