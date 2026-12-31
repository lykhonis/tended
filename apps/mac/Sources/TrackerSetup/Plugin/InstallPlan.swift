/// What an install would create, for the owner to confirm.
public struct InstallPlan: Sendable, Equatable {
  /// The part of the plan that is the skill's. A plan without it installs the plugin alone.
  public struct Skill: Sendable, Equatable {
    public let folder: String
    /// Every folder and file that would be created for the skill, in the same form as those of the plugin.
    public let paths: [String]
    public let body: String
    public let isReplacement: Bool

    public init(folder: String, paths: [String], body: String, isReplacement: Bool) {
      self.folder = folder
      self.paths = paths
      self.body = body
      self.isReplacement = isReplacement
    }
  }

  public let pluginFolder: String
  /// Every folder and file that would be created, each as an absolute path and after the folder it is in. Those of the
  /// skill are in `skill` only.
  public let paths: [String]
  public let skill: Skill?
  public let replacesPlugin: Bool

  public init(pluginFolder: String, paths: [String], skill: Skill? = nil, replacesPlugin: Bool) {
    self.pluginFolder = pluginFolder
    self.paths = paths
    self.skill = skill
    self.replacesPlugin = replacesPlugin
  }
}

public struct RemovalResult: Sendable, Equatable {
  // opencode may keep an entry for this folder in its list of projects, which its interface cannot remove.
  public let projectLeftInOpencode: String?
  public let pluginRemoved: Bool
  public let skillRemoved: Bool

  public init(projectLeftInOpencode: String?, pluginRemoved: Bool, skillRemoved: Bool) {
    self.projectLeftInOpencode = projectLeftInOpencode
    self.pluginRemoved = pluginRemoved
    self.skillRemoved = skillRemoved
  }
}

/// Why an install or a removal was refused. The configuration folder of opencode is as it was, unless a case says more.
/// A removal reports what is wrong with the skill after the plugin is gone. An install that finds the skill changed
/// while it ran reports it after the plugin is in place.
public enum InstallError: Error, Equatable {
  /// Something of the name of the plugin or of the confirmed skill is there that is not ours.
  case foreignFolder
  /// Something that is not ours took the place of a folder of ours during an operation, was moved away with it and
  /// could not be moved back. It is kept at this path, and the app never deletes it.
  case foreignFolderKept(path: String)
  /// Another copy of the app is changing the plugin or the skill and did not finish in time.
  case busy
  /// The configuration folder of opencode is on another volume than the folders of the app.
  case otherVolume
  /// A debug build changes only the configuration of the separate opencode.
  case outsideSandbox
  /// The install would create something that is not in the plan.
  case planChanged
  /// The plugin the app carries holds something that is neither a file nor a folder.
  case unsupportedEntry(path: String)
}
