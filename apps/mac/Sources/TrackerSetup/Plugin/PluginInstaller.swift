import Foundation
import TrackerCore

/// Puts the plugin and the skill into the configuration folder of opencode, checks them there and takes them away. It
/// changes nothing else in that folder, and puts each of the two in place or takes it away in one step, the plugin
/// first. Its operations run one at a time, and not at the same time as those of another copy of the app.
public actor PluginInstaller {
  private let opencode: any OpencodeRunning
  private let files: any SetupFiles
  private let paths: AppPaths
  private let bundledPlugin: String
  private let productName: String
  private let environment: [String: String]
  private let wait: @Sendable (Duration) async throws -> Void
  private let lock: InstallLock

  /// Where the last check found the configuration of opencode.
  private var checkedConfig: String?
  private var isBusy = false
  private var waiting: [CheckedContinuation<Void, Never>] = []

  // Reading and writing files blocks, so it gets a queue of its own.
  private let queue = DispatchSerialQueue(label: "plugin-installer")
  public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

  /// `bundledPlugin` is the folder of the plugin the app carries, and `environment` that of the app. `productName` is
  /// the name of the app, which the skill has in its own. An installed skill with another one is damaged: an install
  /// replaces it and a removal takes it away, as long as its install file is there. `wait` returns after the given time.
  public init(
    opencode: any OpencodeRunning, files: any SetupFiles, paths: AppPaths, bundledPlugin: String, productName: String,
    environment: [String: String], wait: @escaping @Sendable (Duration) async throws -> Void
  ) {
    self.opencode = opencode
    self.files = files
    self.paths = paths
    self.bundledPlugin = bundledPlugin
    self.productName = productName
    self.environment = environment
    self.wait = wait
    lock = InstallLock(files: files, paths: paths, wait: wait)
  }

  /// Where the plugin goes, whatever is there now.
  public func folder() async throws -> String {
    try await oneAtATime { try folders(in: await opencode.configDirectory()).plugin.path }
  }

  /// What an install of the plugin alone would create now. Changes nothing, and throws what the install would.
  public func plan() async throws -> InstallPlan { try await plan(skillBody: nil) }

  /// With a body, the plan has the skill too, unless something that is not ours has its place.
  public func plan(skillBody: String?) async throws -> InstallPlan {
    try await oneAtATime {
      let config = try await opencode.configDirectory()
      return try await looking {
        let folders = try folders(in: config, skillBody: skillBody)
        let plugin = try changeablePlace(of: folders.plugin)
        let created = try createdForTheApp() + plugin.created
        var skill: InstallPlan.Skill?
        if let skillBody, try place(of: folders.skill).found != .foreign {
          skill = try plannedSkill(folders.skill, body: skillBody)
        }
        return InstallPlan(
          pluginFolder: plugin.owned.path, paths: created, skill: skill, replacesPlugin: plugin.found != .absent)
      }
    }
  }

  /// Installs what the plan names, over folders of ours when there are some. It creates nothing that is not in the
  /// plan.
  public func install(_ plan: InstallPlan) async throws {
    try await oneAtATime {
      let config = try await opencode.configDirectory()
      func plannedPlaces() throws -> [Place] {
        let folders = try folders(in: config, skillBody: plan.skill?.body)
        let plugin = try changeablePlace(of: folders.plugin)
        let createdForTheApp = try createdForTheApp()
        try refuse(createdForTheApp, unlessIn: plan.paths)
        try refuse(plugin.created, unlessIn: plan.paths)
        guard let planned = plan.skill else { return [plugin] }
        return [plugin, try plannedSkillPlace(folders.skill, as: planned)]
      }
      try refuseWithoutLockFile(plannedPlaces)
      try await whileLocked {
        let owned = try folders(in: config).all
        let staging = staging(for: owned)
        for folder in owned { try staging.giveBackLeftover(of: folder) }
        let places = try plannedPlaces()
        try staging.empty()
        let built = try places.map { place in
          let path = staging.newPath()
          try place.owned.build(path)
          return path
        }
        for (place, built) in zip(places, built) {
          if place.found != .absent { try staging.takeAway(place.owned) }
          try files.createMissingFolders(to: place.owned.parent)
          try staging.move(built, to: place.owned.path)
        }
      }
    }
  }

  /// Looks at the folder first, and asks opencode only about a whole and current one, and only when opencode runs.
  public func check() async throws -> PluginHealth {
    try await oneAtATime {
      let config = try await opencode.configDirectory()
      checkedConfig = config
      if let problem = try await looking({ try problem(in: config) }) { return problem }
      try files.createMissingFolders(to: paths.checkLocation)
      let check = PluginCheck(opencode: opencode, files: files, location: paths.checkLocation, wait: wait)
      let health: PluginHealth
      do {
        health = try await check.health(ofPluginAt: folders(in: config).plugin.path)
      } catch OpencodeError.notRunning {
        health = .notAsked
      }
      // Another copy of the app can have changed the plugin while opencode was asked.
      return try await looking { try problem(in: config) } ?? health
    }
  }

  /// Looks at the folder again where the last check found it, and runs no command. `nil` when it is whole and current, or
  /// was not checked yet.
  public func folderProblem() async throws -> PluginHealth? {
    try await oneAtATime {
      guard let checkedConfig else { return nil }
      return try await looking { try problem(in: checkedConfig) }
    }
  }

  public func skillState(body: String) async throws -> SkillState {
    try await oneAtATime {
      let config = try await opencode.configDirectory()
      return try await looking {
        let skill = try folders(in: config, skillBody: body).skill
        return switch try installedSkill(skill) {
        case .absent: .notInstalled
        case .foreign: .placeTaken(path: skill.path)
        case .damaged: .damaged
        case .whole(let isCurrent): isCurrent ? .installed : .outdated
        }
      }
    }
  }

  @discardableResult
  public func remove() async throws -> RemovalResult {
    try await oneAtATime {
      let config = try await opencode.configDirectory()
      try refuseWithoutLockFile { try changeablePlace(of: folders(in: config).plugin) }
      return try await whileLocked {
        let folders = try folders(in: config)
        let staging = staging(for: folders.all)
        let plugin = try removePluginAfterLeftovers(folders, staging)
        let skill = try removableSkill(folders.skill)
        if let skill { try staging.takeAway(skill.owned) }
        return RemovalResult(
          projectLeftInOpencode: plugin.project, pluginRemoved: plugin.isRemoved, skillRemoved: skill != nil)
      }
    }
  }

  private func removePluginAfterLeftovers(_ folders: OwnedFolders, _ staging: StagingFolder) throws -> (
    project: String?, isRemoved: Bool
  ) {
    let skillLeftover = Result { try staging.giveBackLeftover(of: folders.skill) }
    let plugin: (project: String?, isRemoved: Bool)
    do {
      plugin = try removePlugin(folders.plugin, staging)
    } catch {
      // It can name the only place where a folder that is not ours is kept.
      try skillLeftover.get()
      throw error
    }
    try skillLeftover.get()
    return plugin
  }

  private func removePlugin(_ plugin: OwnedFolder, _ staging: StagingFolder) throws -> (
    project: String?, isRemoved: Bool
  ) {
    try staging.giveBackLeftover(of: plugin)
    let place = try changeablePlace(of: plugin)
    let wasChecked = try files.kind(of: paths.checkLocation) == .folder
    try staging.empty()
    if place.found != .absent { try staging.takeAway(plugin) }
    if wasChecked { try files.removeFolderIfEmpty(paths.checkLocation) }
    return (wasChecked ? paths.checkLocation : nil, place.found != .absent)
  }

  private func removableSkill(_ skill: OwnedFolder) throws -> Place? {
    switch try installedSkill(skill) {
    case .absent, .foreign: nil
    case .damaged, .whole: try changeablePlace(of: skill)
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

  /// A refusal creates nothing, not even the file of the lock. With that file, the operation refuses under the lock.
  private func refuseWithoutLockFile<Value>(_ look: () throws -> Value) throws {
    if try files.kind(of: lock.path) == nil { _ = try look() }
  }

  /// Between two steps of another copy of the app, the plugin can look missing or not ours. Without the file of the
  /// lock no copy has changed anything yet, and a look creates nothing.
  private func looking<Value>(_ look: () throws -> Value) async throws -> Value {
    try files.kind(of: lock.path) == nil ? look() : await whileLocked(look)
  }

  // MARK: Where a folder of ours goes

  private struct Place {
    let owned: OwnedFolder
    let found: InstalledFolder
    /// What an install would create there.
    let created: [String]
  }

  private struct OwnedFolders {
    let plugin: OwnedFolder
    let skill: OwnedFolder

    var all: [OwnedFolder] { [plugin, skill] }
  }

  /// The body matters only to an install of the skill and to whether the skill is current.
  private func folders(in config: String, skillBody: String? = nil) throws -> OwnedFolders {
    let plugin = try BundledPlugin(folder: bundledPlugin, files: files)
    let skill = SkillText(productName: productName, body: skillBody ?? "")
    return OwnedFolders(
      plugin: .plugin(plugin, in: config, paths: paths, files: files),
      skill: .skill(skill, in: config, paths: paths, files: files))
  }

  /// Without a folder for skills there is no skill, whatever has the place of that folder.
  private func installedSkill(_ skill: OwnedFolder) throws -> InstalledFolder {
    guard let parent = files.resolve(skill.parent), try files.kind(of: parent) == .folder else { return .absent }
    return try InstalledFolder(at: skill.path, as: skill, files: files)
  }

  /// `nil` when the plugin's folder is whole and of the version the app carries.
  private func problem(in config: String) throws -> PluginHealth? {
    switch try place(of: folders(in: config).plugin).found {
    case .absent: .notInstalled
    case .foreign: .foreignFolder
    case .damaged: .damaged
    case .whole(let isCurrent): isCurrent ? nil : .outdated
    }
  }

  private func plannedSkill(_ skill: OwnedFolder, body: String) throws -> InstallPlan.Skill {
    let place = try changeablePlace(of: skill)
    return InstallPlan.Skill(
      folder: place.owned.path, paths: place.created, body: body, isReplacement: place.found != .absent)
  }

  private func plannedSkillPlace(_ skill: OwnedFolder, as planned: InstallPlan.Skill) throws -> Place {
    let place = try changeablePlace(of: skill)
    try refuse(place.created, unlessIn: planned.paths)
    return place
  }

  private func createdForTheApp() throws -> [String] {
    try files.missingFolders(to: paths.staging) + (files.kind(of: lock.path) == nil ? [lock.path] : [])
  }

  private func refuse(_ created: [String], unlessIn planned: [String]) throws {
    guard Set(created).isSubset(of: planned) else { throw InstallError.planChanged }
  }

  private func place(of owned: OwnedFolder) throws -> Place {
    Place(
      owned: owned, found: try InstalledFolder(at: owned.path, as: owned, files: files),
      created: try files.missingFolders(to: owned.parent) + [owned.path]
        + owned.content.sorted().map { "\(owned.path)/\($0)" })
  }

  private func staging(for owned: [OwnedFolder]) -> StagingFolder {
    StagingFolder(files: files, paths: paths, owned: owned, allowsChanging: allowsChanging)
  }

  private func allowsChanging(_ parent: String) throws -> Bool {
    try SandboxRule.allowsChanging(files.nearestExisting(to: parent), environment: environment, files: files)
  }

  /// The place, when the app may change it and can do so in one step.
  private func changeablePlace(of owned: OwnedFolder) throws -> Place {
    let place = try place(of: owned)
    guard try allowsChanging(owned.parent) else { throw InstallError.outsideSandbox }
    let changed = try files.nearestExisting(to: owned.parent)
    guard place.found != .foreign else { throw InstallError.foreignFolder }
    guard try files.volume(of: changed) == files.volume(of: files.nearestExisting(to: paths.staging)) else {
      throw InstallError.otherVolume
    }
    return place
  }
}
