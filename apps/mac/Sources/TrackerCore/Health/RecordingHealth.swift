/// Whether the plugin is in place and opencode has loaded it.
public enum PluginHealth: Sendable, Equatable {
  case notInstalled
  /// Something of the plugin's name is there that is not ours.
  case foreignFolder
  case damaged
  /// Another one than the app would install now.
  case outdated
  /// The plugin is in place and opencode lists it as active.
  case installed
  /// The plugin is in place. opencode does not run, so it was not asked.
  case notAsked
  /// The plugin is in place. opencode lists nothing at all, as it does until it has loaded its plugins.
  case loading
  /// The plugin is in place and opencode lists others, but not this one.
  case notLoaded
  case loadFailed(message: String)
}

public enum RecordingState: Sendable, Equatable {
  case recording
  /// Any value but `installed`.
  case plugin(PluginHealth)
  /// `missing` or `notWritable`.
  case spoolFolder(SpoolFolderState)
  /// The plugin is loaded and no writer is alive.
  case notWriting
}

public enum RecordingHealth {
  /// The first problem on the way from the plugin to the spool, or `recording` when there is none.
  public static func state(plugin: PluginHealth, spool: SpoolStatus) -> RecordingState {
    guard plugin == .installed else { return .plugin(plugin) }
    guard spool.folder == .ok else { return .spoolFolder(spool.folder) }
    return spool.liveServerWriters > 0 ? .recording : .notWriting
  }
}
