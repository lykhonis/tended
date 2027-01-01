import TrackerCore

public enum ConfigFileState: String, Sendable, Equatable, CaseIterable {
  case current, invalid, missing, conflict
}

/// The app holds a change of its own that the file does not have yet, and the file was edited in the meantime.
public struct ConfigConflict: Sendable, Equatable {
  /// The file this conflict describes.
  public let file: ConfigFileID
  /// From the configuration in force to the file; empty when the file gives no document.
  public let changes: [ConfigChange]
  /// Why the file cannot be accepted; empty when it can.
  public let issues: [ConfigIssue]

  public init(file: ConfigFileID, changes: [ConfigChange], issues: [ConfigIssue]) {
    self.file = file
    self.changes = changes
    self.issues = issues
  }
}

/// The latest version that is not undone and changed any value, when it was accepted since the service started. After an
/// undo that is the change before the undone one. It is not the version in force when only comments or order were
/// changed after it.
public struct ConfigNotice: Sendable, Equatable {
  public let version: Int
  public let changes: [ConfigChange]
  public let appliesFrom: LocalDay
  /// An undo of this version replaces the file with the starter file.
  public let undoLeavesStarter: Bool

  public init(version: Int, changes: [ConfigChange], appliesFrom: LocalDay, undoLeavesStarter: Bool) {
    self.version = version
    self.changes = changes
    self.appliesFrom = appliesFrom
    self.undoLeavesStarter = undoLeavesStarter
  }
}

/// Why the last look could not settle what the file holds. The next look tries again.
public enum ConfigLookProblem: Sendable, Equatable {
  /// The store could not be read, or could not take the edit in the file.
  case storeFailed
  /// The file was another one at every reading, so nothing in it was accepted.
  case fileKeepsChanging
}

/// Everything the service shows the interface.
public struct ConfigOverview: Sendable, Equatable {
  public let state: ConfigFileState
  /// Why the file cannot be accepted, in the state `invalid`.
  public let issues: [ConfigIssue]
  /// The file that the issues are of, in the state `invalid`.
  public let invalidFile: ConfigFileID?
  /// nil when none is in force, or while nobody knows which one is.
  public let versionInForce: Int?
  public let capture: CaptureSettings
  public let notice: ConfigNotice?
  /// Every change from the file that widened what is recorded and that the owner has not reviewed, the oldest first.
  public let captureWidenings: [CaptureWidening]
  /// In the state `conflict`.
  public let conflict: ConfigConflict?
  /// The configuration file could not be written, and file and store have not agreed since.
  public let fileWriteFailed: Bool
  /// The next change made in the app will replace the comments, order or quoting of the file.
  public let fileDiffersFromAppLayout: Bool
  /// nil when the last look settled.
  public let lookProblem: ConfigLookProblem?

  public init(
    state: ConfigFileState, issues: [ConfigIssue], versionInForce: Int?, capture: CaptureSettings,
    notice: ConfigNotice?, captureWidenings: [CaptureWidening], conflict: ConfigConflict?, fileWriteFailed: Bool,
    fileDiffersFromAppLayout: Bool, lookProblem: ConfigLookProblem? = nil, invalidFile: ConfigFileID? = nil
  ) {
    self.state = state
    self.issues = issues
    self.invalidFile = invalidFile
    self.versionInForce = versionInForce
    self.capture = capture
    self.notice = notice
    self.captureWidenings = captureWidenings
    self.conflict = conflict
    self.fileWriteFailed = fileWriteFailed
    self.fileDiffersFromAppLayout = fileDiffersFromAppLayout
    self.lookProblem = lookProblem
  }
}
