/// A spool line that could not be stored.
public struct IngestIssue: Sendable, Equatable {
  public let file: String
  /// Where the line starts in the file, in bytes.
  public let offset: Int64
  public let reason: IngestIssueReason
  /// When the line was read, in milliseconds since 1970 in UTC.
  public let at: Int64

  public init(file: String, offset: Int64, reason: IngestIssueReason, at: Int64) {
    self.file = file
    self.offset = offset
    self.reason = reason
    self.at = at
  }
}

/// What one read of a spool file gave.
public struct SpoolBatch: Sendable {
  public let file: String
  public let observations: [Observation]
  public let issues: [IngestIssue]
  /// The reader's new offset in the file, in bytes.
  public let position: Int64
  /// In milliseconds since 1970 in UTC.
  public let receivedAt: Int64

  public init(
    file: String, observations: [Observation], issues: [IngestIssue], position: Int64, receivedAt: Int64
  ) {
    self.file = file
    self.observations = observations
    self.issues = issues
    self.position = position
    self.receivedAt = receivedAt
  }
}

/// Which observations to read. A field that is `nil` leaves nothing out; an empty set leaves out everything.
public struct ObservationQuery: Sendable {
  public var range: TimeRange?
  public var kinds: Set<String>?
  public var sessionIDs: Set<String>?

  public init(range: TimeRange? = nil, kinds: Set<String>? = nil, sessionIDs: Set<String>? = nil) {
    self.range = range
    self.kinds = kinds
    self.sessionIDs = sessionIDs
  }
}

public struct IngestHealth: Sendable, Equatable {
  /// How many lines could not be stored, for every reason, with zero when there is none.
  public let issues: [IngestIssueReason: Int]
  /// How many lines the plugin could not record, for every reason, with zero when there is none.
  public let droppedLines: [DropReason: Int]
  /// The time of the last observation whose kind means activity.
  public let lastActivityAt: Int64?

  public init(issues: [IngestIssueReason: Int], droppedLines: [DropReason: Int], lastActivityAt: Int64?) {
    self.issues = issues
    self.droppedLines = droppedLines
    self.lastActivityAt = lastActivityAt
  }
}

public protocol ObservationStoring: Sendable {
  /// Stores the observations, the issues and the position, or none of them. An observation whose identifier is stored
  /// already is left out. Returns how many observations were new.
  func store(_ batch: SpoolBatch) throws -> Int

  /// Stores observations the app made, all or none. Returns how many were new.
  func insert(_ observations: [Observation], receivedAt: Int64) throws -> Int

  /// Ordered by time, then by identifier.
  func observations(_ query: ObservationQuery) throws -> [Observation]

  func spoolPosition(file: String) throws -> Int64?

  /// The spool files with a stored position.
  func spoolFiles() throws -> Set<String>

  /// For a spool file that was deleted.
  func forgetSpoolFile(_ file: String) throws

  func ingestHealth() throws -> IngestHealth
}

/// Records when the app was running.
public protocol RunRecording: Sendable {
  /// Returns the identifier of the run.
  func startRun(at: Int64) throws -> String
  func runAlive(id: String, at: Int64) throws
  func stopRun(id: String, at: Int64) throws
}
