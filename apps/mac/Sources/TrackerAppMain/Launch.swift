import Foundation
import TrackerApp
import TrackerCollect
import TrackerCore
import TrackerSetup
import TrackerStore

/// What this start of the app has to work with.
struct Launch: Sendable {
  /// The app must not start when this is a failure.
  static let attempt = Result { () throws(SandboxError) in
    try Launch(bundle: .main, environment: ProcessInfo.processInfo.environment)
  }

  static var current: Launch {
    switch attempt {
    case .success(let launch): launch
    case .failure: fatalError("The app was started although its launch was refused.")
    }
  }

  let name: String
  private let environment: [String: String]
  private let isInSandbox: Bool
  private let paths: AppPaths
  private let bundledPlugin: String
  private let claim: Result<FileLock?, any Error>

  private init(bundle: Bundle, environment: [String: String]) throws(SandboxError) {
    guard let name = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String,
      let resources = bundle.resourceURL
    else { fatalError("The app runs only from its bundle.") }
    self.name = name
    self.environment = environment
    isInSandbox = try AppPaths.sandbox(in: environment) != nil
    paths = try AppPaths(bundleName: name, homeDirectory: NSHomeDirectory(), environment: environment)
    bundledPlugin = resources.appending(path: "plugin").path(percentEncoded: false)
    claim = Result { [paths] in try SupportFolder.claim(paths, files: SystemSetupFiles()) }
  }

  var isSecondCopy: Bool {
    if case .success(nil) = claim { true } else { false }
  }

  /// The one clock of the app, in milliseconds since 1970 in UTC.
  @Sendable private static func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

  @MainActor func model() -> AppModel {
    let build = BuildMode(isInSandbox: isInSandbox)
    return AppModel(
      name: name, paths: paths, build: build,
      login: LoginItemModel(service: SystemLoginItem(), isAvailable: build.canStartAtLogin), now: Self.now,
      open: services)
  }

  private func services() throws -> AppServices {
    _ = try claim.get()
    let database = try TrackerDatabase(path: paths.database)
    let store = ObservationStore(database: database)
    let activity = RecordingActivity()

    let reader = SpoolReader(
      files: SystemSpoolFiles(folder: paths.spool, asideFolder: paths.unreadSpool), store: store,
      watcher: FolderWatcher(folder: paths.spool),
      processExists: ProcessCheck.exists, now: Self.now, untilRetry: { try await Task.sleep(for: .seconds(60)) },
      onStored: activity.stored, report: activity.report)
    let monitor = PresenceMonitor(
      system: SystemPresence(now: Self.now), store: store, runs: RunStore(database: database), now: Self.now,
      report: activity.report)
    let opencode = OpencodeCommand(
      environment: environment, loginShell: LoginShell.ofCurrentUser(), processExists: ProcessCheck.exists)
    let installer = PluginInstaller(
      opencode: opencode, files: SystemSetupFiles(), paths: paths, bundledPlugin: bundledPlugin, productName: name,
      environment: environment, wait: { try await Task.sleep(for: $0) })

    return AppServices(
      store: store, installer: installer, spoolStatus: { reader.status() },
      opencodeProcess: { try await opencode.serviceProcess() }, activity: activity,
      readSpool: { try await reader.run() }, watchPresence: { try await monitor.run() })
  }
}
