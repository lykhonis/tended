/// Why an import stored nothing of a session.
public enum ImportSkipReason: String, Sendable, CaseIterable {
  /// opencode reported a failure, did not answer in time, or could not be run.
  case commandFailed
  /// opencode answered with something else than it was asked for.
  case unexpectedOutput
}

/// What one history import did.
public struct ImportSummary: Sendable, Equatable {
  /// What the import covered.
  public let range: TimeRange
  public let sessionsStored: Int
  /// Only those that were not stored before.
  public let observationsStored: Int
  /// How many sessions were skipped, for every reason, with zero when there is none.
  public let skipped: [ImportSkipReason: Int]

  public init(range: TimeRange, sessionsStored: Int, observationsStored: Int, skipped: [ImportSkipReason: Int]) {
    self.range = range
    self.sessionsStored = sessionsStored
    self.observationsStored = observationsStored
    self.skipped = skipped
  }
}
