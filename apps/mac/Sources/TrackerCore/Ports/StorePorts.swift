public enum CorrectionAddResult: Sendable, Equatable {
  case added, correctionsChanged, configChanged
}

/// Keeps the owner's corrections. None is ever deleted.
public protocol CorrectionStoring: Sendable {
  func add(_ correction: Correction) throws

  /// Stores it only while the stored corrections, reverted ones included, and the stored history of the configuration
  /// are those given. The same correction stored before, and not reverted since, is `added`, whatever else changed.
  func add(
    _ correction: Correction, ifStoredAre known: [Correction], under config: ConfigHistory
  ) throws -> CorrectionAddResult

  /// Fails for a correction that is already reverted.
  func revert(correctionID: String, at: Int64) throws

  /// All of them, reverted ones included, in the order in which they were created.
  func corrections() throws -> [Correction]
}

/// Keeps what each history import covered.
public protocol ImportStoring: Sendable {
  /// For an import whose sessions are all stored.
  func recordImport(range: TimeRange, sessionIDs: Set<String>, at: Int64) throws

  /// In the order in which they were recorded.
  func imports() throws -> [ImportRecord]
}

/// A report as it was issued.
public struct ReportSnapshot: Sendable, Equatable, Codable {
  public let id: String
  public let clientID: String
  /// The first day of the report.
  public let startDay: LocalDay
  /// The last day of the report, which is part of it.
  public let endDay: LocalDay
  public let lines: [ReportLine]
  /// In milliseconds since 1970 in UTC.
  public let createdAt: Int64

  public init(
    id: String, clientID: String, startDay: LocalDay, endDay: LocalDay, lines: [ReportLine], createdAt: Int64
  ) {
    self.id = id
    self.clientID = clientID
    self.startDay = startDay
    self.endDay = endDay
    self.lines = lines
    self.createdAt = createdAt
  }

  public func hasSameContent(as other: ReportSnapshot) -> Bool {
    clientID == other.clientID && startDay == other.startDay && endDay == other.endDay && lines == other.lines
  }
}

public enum SnapshotSaveError: Error, Equatable {
  case otherContent(id: String)
}

/// Keeps every saved report. None is ever changed.
public protocol SnapshotStoring: Sendable {
  /// A caller that tries again passes the same id, because another id stores a second copy for good.
  func saveSnapshot(_ snapshot: ReportSnapshot) throws

  /// Those with a day in common with the given ones, both ends included, in the order in which they were saved.
  func snapshots(
    clientID: String, overlapping days: (start: LocalDay, end: LocalDay)
  ) throws -> [ReportSnapshot]
}

/// Loads what a calculation needs. Nothing else puts a `CalculationInput` together.
public protocol CalculationLoading: Sendable {
  /// What gives the same result for the range as everything stored would. `config` nil takes the stored history; a
  /// preview passes its own.
  /// Any range, even an empty one, holds every stored change of the time zone, because the days of a report need them.
  func calculationInput(range: TimeRange, now: Int64, config: ConfigHistory?) throws -> CalculationInput

  /// A stream of its own for each caller, with an element after every write that changed the store. Writes that follow
  /// each other before the caller looks give one.
  var changes: AsyncStream<Void> { get }
}
