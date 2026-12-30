import TrackerCore
import TrackerSetup

/// The plugin in opencode's configuration folder, as the app checks and changes it.
public protocol PluginInstalling: Sendable {
  func check() async throws -> PluginHealth
  /// What is wrong with the folder of the plugin by now. `nil` when nothing is, or it was not checked yet.
  func folderProblem() async throws -> PluginHealth?
  /// Where the plugin goes.
  func folder() async throws -> String
  func plan() async throws -> InstallPlan
  func install(_ plan: InstallPlan) async throws
  func remove() async throws -> RemovalResult
}

extension PluginInstaller: PluginInstalling {}
