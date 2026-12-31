import TrackerCore

/// A version that is stored counts as accepted also when the file could not be written.
public enum SubmitResult: Sendable, Equatable {
  case accepted(version: Int)
  /// Another version is in force than the one that was shown.
  case notLatest
  case invalid([ConfigIssue])
  case textWouldLoseValues
  /// The file holds an edit that the service has not decided about yet.
  case fileChanged
  case fileInvalid
  case fileConflict
  /// The start day is no day as `YYYY-MM-DD`.
  case noSuchDay
}

/// The text in force, in the file.
public enum WrittenText: Sendable, Equatable {
  /// What the app writes for an empty configuration.
  case starter
  case version
}

/// What an undo did to the file.
public enum UndoneFile: Sendable, Equatable {
  case holds(WrittenText)
  /// The write failed, the file was edited meanwhile, or the store could not be read.
  case notWritten
}

public enum UndoResult: Sendable, Equatable {
  case undone(UndoneFile)
  /// Another version is in force than the one that was shown, or the version is not the one an undo takes.
  case notLatest
  /// The identifiers that would go and that a correction, a pin or a saved report names.
  case referenced([String])
  /// The file holds an edit that the service has not decided about yet.
  case fileChanged
  case fileInvalid
  case fileConflict
}

public enum ApplyFromResult: Sendable, Equatable {
  case applied
  /// The version is not the latest one that changed a value.
  case notLatest
  /// The text is no day as `YYYY-MM-DD`.
  case noSuchDay
}

public enum ConflictSide: Sendable, Equatable {
  case file, app
}

public enum ConflictResult: Sendable, Equatable {
  case resolved
  /// The file is not the one whose changes were shown.
  case fileChanged
  case fileInvalid
  case writeFailed
}

public enum RestoreResult: Sendable, Equatable {
  case restored(WrittenText)
  /// The file holds another text than the one to replace. Nothing was written over it.
  case fileChanged
  case writeFailed
}
