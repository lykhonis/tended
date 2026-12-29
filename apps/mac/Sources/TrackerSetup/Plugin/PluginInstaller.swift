import Foundation
import TrackerCore

/// Puts the plugin into the configuration folder of opencode, checks it there and takes it away. It changes nothing
/// else in that folder, and puts the plugin in place or takes it away in one step. Its operations run one at a time, and
/// not at the same time as those of another copy of the app.
public actor PluginInstaller {
  private let opencode: any OpencodeRunning
  private let files: any SetupFiles
  private let paths: AppPaths
  private let bundledPlugin: String
  private let environment: [String: String]
  private let wait: @Sendable (Duration) async throws -> Void
  private let lock: InstallLock

  private var isBusy = false
  private var waiting: [CheckedContinuation<Void, Never>] = []

  // Reading and writing files blocks, so it gets a queue of its own.
  private let queue = DispatchSerialQueue(label: "plugin-installer")
  public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

  /// `bundledPlugin` is the folder of the plugin the app carries, and `environment` that of the app. `wait` returns
  /// after the given time.
  public init(
    opencode: any OpencodeRunning, files: any SetupFiles, paths: AppPaths, bundledPlugin: String,
    environment: [String: String], wait: @escaping @Sendable (Duration) async throws -> Void
  ) {
    self.opencode = opencode
    self.files = files
    self.paths = paths
    self.bundledPlugin = bundledPlugin
    self.environment = environment
    self.wait = wait
    lock = InstallLock(files: files, paths: paths, wait: wait)
  }

  /// What an install would create now. Changes nothing, and throws what the install would.
  public func plan() async throws -> InstallPlan {
    try await oneAtATime {
      let config = try await opencode.configDirectory()
      return try await looking { try changeablePlace(in: config).plan }
    }
  }

  /// Installs the plugin, over a folder of ours when there is one. It creates nothing that is not in the plan.
  public func install(_ plan: InstallPlan) async throws {
    try await oneAtATime {
      let config = try await opencode.configDirectory()
      func plannedPlace() throws -> Place {
        let place = try changeablePlace(in: config)
        guard Set(place.plan.paths).isSubset(of: plan.paths) else { throw InstallError.planChanged }
        return place
      }
      // A refusal creates nothing, not even the file of the lock.
      _ = try await looking(plannedPlace)
      try await whileLocked {
        let place = try plannedPlace()
        let staging = StagingFolder(files: files, paths: paths, pluginName: place.plugin.name)
        try staging.empty(folder: place.folder)
        let built = staging.newPath()
        try place.plugin.build(at: built, spoolDirectory: paths.spool, files: files)
        if place.found != .absent { try staging.takeAway(place.folder) }
        try files.createMissingFolders(to: place.plugins)
        try staging.move(built, to: place.folder)
      }
    }
  }

  /// Looks at the folder first, and asks opencode only about a whole one of this version.
  public func check() async throws -> PluginHealth {
    try await oneAtATime {
      let config = try await opencode.configDirectory()
      let place = try await looking { try self.place(in: config) }
      if let problem = place.problem { return problem }
      try files.createMissingFolders(to: paths.checkLocation)
      let check = PluginCheck(opencode: opencode, files: files, location: paths.checkLocation, wait: wait)
      let health = try await check.health(ofPluginAt: place.folder)
      // Another copy of the app can have changed the plugin while opencode was asked.
      return try await looking { try self.place(in: config).problem } ?? health
    }
  }

  /// Removes the plugin and the empty check folder. Without a plugin it only clears what an earlier removal left.
  @discardableResult
  public func remove() async throws -> RemovalResult {
    try await oneAtATime {
      let config = try await opencode.configDirectory()
      _ = try await looking { try changeablePlace(in: config) }
      return try await whileLocked {
        let place = try changeablePlace(in: config)
        let staging = StagingFolder(files: files, paths: paths, pluginName: place.plugin.name)
        let wasChecked = try files.kind(of: paths.checkLocation) == .folder
        try staging.empty(folder: place.folder)
        if place.found != .absent { try staging.takeAway(place.folder) }
        if wasChecked { try files.removeFolderIfEmpty(paths.checkLocation) }
        return RemovalResult(projectLeftInOpencode: wasChecked ? paths.checkLocation : nil)
      }
    }
  }

  // MARK: One at a time

  /// An actor alone lets another call in at every `await`.
  private func oneAtATime<Value>(_ operation: () async throws -> Value) async rethrows -> Value {
    if isBusy {
      await withCheckedContinuation { waiting.append($0) }
    }
    isBusy = true
    defer {
      if waiting.isEmpty { isBusy = false } else { waiting.removeFirst().resume() }
    }
    return try await operation()
  }

  /// The work itself never waits, so another copy of the app gets its turn soon.
  private func whileLocked<Value>(_ work: () throws -> Value) async throws -> Value {
    let held = try await lock.acquire()
    defer { held.release() }
    return try work()
  }

  /// Between two steps of another copy of the app, the plugin can look missing or not ours. Without the file of the
  /// lock no copy has changed anything yet, and a look creates nothing.
  private func looking<Value>(_ look: () throws -> Value) async throws -> Value {
    try files.kind(of: lock.path) == nil ? look() : await whileLocked(look)
  }

  // MARK: Where the plugin goes

  private struct Place {
    let plugin: BundledPlugin
    /// The folder of opencode that holds a folder for each plugin. It can be missing.
    let plugins: String
    let folder: String
    let found: InstalledFolder
    let plan: InstallPlan

    /// `nil` when the plugin is whole and of the version the app carries.
    var problem: PluginHealth? {
      switch found {
      case .absent: .notInstalled
      case .foreign: .foreignFolder
      case .damaged: .damaged
      case .whole(let version): version == plugin.version ? nil : .outdated
      }
    }
  }

  private func place(in config: String) throws -> Place {
    let plugins = "\(config)/plugins"
    let folder = "\(plugins)/\(paths.pluginFolderName)"
    let plugin = try BundledPlugin(folder: bundledPlugin, files: files)
    let content = (plugin.entries.map(\.path) + [InstallFile.name]).sorted().map { "\(folder)/\($0)" }
    let ofTheApp = try files.missingFolders(to: paths.staging) + (files.kind(of: lock.path) == nil ? [lock.path] : [])
    let created = try ofTheApp + files.missingFolders(to: plugins) + [folder] + content
    return Place(
      plugin: plugin, plugins: plugins, folder: folder,
      found: try InstalledFolder(at: folder, pluginName: plugin.name, files: files),
      plan: InstallPlan(pluginFolder: folder, paths: created))
  }

  /// The place, when the app may change it and can do so in one step.
  private func changeablePlace(in config: String) throws -> Place {
    let place = try place(in: config)
    let changed = try files.nearestExisting(to: place.plugins)
    guard SandboxRule.allowsChanging(changed, environment: environment, files: files) else {
      throw InstallError.outsideSandbox
    }
    guard place.found != .foreign else { throw InstallError.foreignFolder }
    guard try files.volume(of: changed) == files.volume(of: files.nearestExisting(to: paths.staging)) else {
      throw InstallError.otherVolume
    }
    return place
  }
}
