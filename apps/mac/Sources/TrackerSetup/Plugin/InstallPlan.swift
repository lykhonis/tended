/// What an install would create, for the owner to confirm.
public struct InstallPlan: Sendable, Equatable {
  public let pluginFolder: String
  /// Every folder and file that would be created, each as an absolute path and after the folder it is in.
  public let paths: [String]

  public init(pluginFolder: String, paths: [String]) {
    self.pluginFolder = pluginFolder
    self.paths = paths
  }
}

public struct RemovalResult: Sendable, Equatable {
  /// The check folder, when there was one. opencode may keep an entry for it in its list of projects, which is harmless
  /// and which its interface cannot remove.
  public let projectLeftInOpencode: String?

  public init(projectLeftInOpencode: String?) {
    self.projectLeftInOpencode = projectLeftInOpencode
  }
}

/// Why an install or a removal was refused. The configuration folder of opencode is as it was, unless a case says more.
public enum InstallError: Error, Equatable {
  /// Something of the plugin's name is there that is not ours.
  case foreignFolder
  /// Something that is not ours took the place of the plugin during the operation, was moved away with it and could not
  /// be moved back. It is kept at this path, and the app never deletes it.
  case foreignFolderKept(path: String)
  /// Another copy of the app is changing the plugin and did not finish in time.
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
