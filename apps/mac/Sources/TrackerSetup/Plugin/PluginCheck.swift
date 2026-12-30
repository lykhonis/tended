import Foundation
import TrackerCore

/// Asks opencode whether it has loaded the plugin. opencode loads a location at the first request for it, and lists
/// the plugin some seconds later.
struct PluginCheck {
  private enum Listing {
    case entry(PluginList.State)
    case others
    /// opencode always lists plugins of its own, so it has not loaded the location yet.
    case nothing
  }

  static let maximumCalls = 20
  static let timeBetweenCalls = Duration.seconds(1)
  /// After a reinstall opencode can still list the failure of the plugin that was there before.
  static let failuresInARow = 6

  let opencode: any OpencodeRunning
  let files: any SetupFiles
  /// An empty folder, so the check makes opencode load no folder of the owner's work.
  let location: String
  let wait: @Sendable (Duration) async throws -> Void

  func health(ofPluginAt folder: String) async throws -> PluginHealth {
    var health = PluginHealth.loading
    var failures = 0
    for call in 1...Self.maximumCalls {
      if call > 1 { try await wait(Self.timeBetweenCalls) }
      switch try await listing(ofPluginAt: folder) {
      case .entry(.active): return .installed
      case .entry(.failed(let error)):
        health = .loadFailed(message: error)
        failures += 1
        if failures == Self.failuresInARow { return health }
      case .others:
        health = .notLoaded
        failures = 0
      case .nothing:
        health = .loading
        failures = 0
      }
    }
    return health
  }

  private func listing(ofPluginAt folder: String) async throws -> Listing {
    let arguments = ["api", "plugin.list", "--param", "location[directory]=\(location)"]
    let answer = try await opencode.run(arguments).successfulOutput()
    guard let list = try? JSONDecoder().decode(PluginList.self, from: answer) else {
      throw OpencodeError.unexpectedOutput
    }
    if list.data.isEmpty { return .nothing }
    guard let installed = files.resolve(folder) else { return .others }
    let entry = list.data.first { entry in
      entry.source.type == "local" && entry.source.path.flatMap(files.resolve) == installed
    }
    return entry.map { .entry($0.state) } ?? .others
  }
}
