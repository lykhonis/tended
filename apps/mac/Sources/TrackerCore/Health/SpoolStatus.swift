public enum SpoolFolderState: Sendable, Equatable {
  case ok, missing, notWritable
}

/// Whether the plugin can write to the spool folder, and whether it does.
public struct SpoolStatus: Sendable, Equatable {
  public let folder: SpoolFolderState
  /// The spool files of a server part whose writer can still add lines.
  public let liveServerWriters: Int

  public init(folder: SpoolFolderState, liveServerWriters: Int) {
    self.folder = folder
    self.liveServerWriters = liveServerWriters
  }
}
