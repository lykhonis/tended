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

  /// This, when it is a problem of the folder itself, which shows without a question to opencode.
  public var folderProblem: PluginHealth? {
    switch self {
    case .notInstalled, .foreignFolder, .damaged, .outdated: self
    case .installed, .notAsked, .loading, .notLoaded, .loadFailed: nil
    }
  }
}

public enum RecordingState: Sendable, Equatable {
  case recording
  /// Nothing is wrong and nothing writes: opencode does not run, or has unloaded what is idle. It writes again with the
  /// next session.
  case ready
  /// Something is wrong with the plugin.
  case plugin(PluginHealth)
  /// `missing` or `notWritable`.
  case spoolFolder(SpoolFolderState)
  /// opencode has loaded the plugin, and it does not write.
  case notWriting
}

/// The opencode that runs in the background, as far as a look at its registration tells.
public enum OpencodeProcess: Sendable, Equatable {
  case running(Int32)
  case none
  /// The look failed.
  case unknown
}

public enum RecordingHealth {
  /// The first problem on the way from the plugin to the spool, or whether it records now when there is none.
  /// `wroteSinceAsked` tells whether a writer was alive when opencode gave this answer about the plugin, or since then.
  ///
  /// Without a live writer only one thing is a fault: opencode lists the plugin as active and none appeared. One that
  /// was there has gone with its location, which opencode unloads when it is idle, or with opencode itself. Then
  /// `asksAgain` tells that the answer is over.
  public static func state(plugin: PluginHealth, spool: SpoolStatus, wroteSinceAsked: Bool) -> RecordingState {
    switch plugin {
    case .notInstalled, .foreignFolder, .damaged, .outdated, .notLoaded, .loadFailed: return .plugin(plugin)
    case .installed, .notAsked, .loading: break
    }
    guard spool.folder == .ok else { return .spoolFolder(spool.folder) }
    if spool.liveServerWriters > 0 { return .recording }
    return plugin == .installed && !wroteSinceAsked ? .notWriting : .ready
  }

  /// Whether what is known about the plugin can be over without the owner doing anything. What opencode said holds as
  /// long as the process that said it, which was `asked`, and `current` is the one of now.
  public static func asksAgain(plugin: PluginHealth, asked: OpencodeProcess, current: OpencodeProcess) -> Bool {
    switch plugin {
    case .notLoaded, .loading: true
    case .installed, .loadFailed: current != asked || current == .unknown
    // Also when it runs since before: it was registered and did not answer.
    case .notAsked: current != .none
    case .notInstalled, .foreignFolder, .damaged, .outdated: false
    }
  }
}
