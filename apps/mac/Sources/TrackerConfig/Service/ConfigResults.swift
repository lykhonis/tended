import TrackerCore

/// A version that is stored counts as accepted also when the file could not be written.
public enum SubmitResult: Sendable, Equatable {
  case accepted(version: Int)
  case invalid([ConfigIssue])
  case textWouldLoseValues
  /// The file holds an edit that the service has not decided about yet.
  case fileChanged
  case fileInvalid
  case fileConflict
  /// The start day is no day as `YYYY-MM-DD`.
  case noSuchDay
}

public enum UndoResult: Sendable, Equatable {
  case undone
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
  /// The file holds the text in force.
  case restored
  /// The file holds another text than the one to replace. Nothing was written over it.
  case fileChanged
  case writeFailed
}
