import TrackerCore

/// A session an import has read, as it is shown to the owner.
public struct ImportedSession: Sendable, Equatable {
  /// As opencode has it; nil when it has none.
  public let title: String?
  /// In milliseconds since 1970 in UTC.
  public let createdAt: Int64

  public init(title: String?, createdAt: Int64) {
    self.title = title
    self.createdAt = createdAt
  }
}

public enum ImportFailure: Sendable, Equatable { case nothingToCover, opencodeFailed, storeFailed, stopped }

public enum ImportPhase: Sendable, Equatable {
  /// The sessions are being listed; there is no total yet.
  case listing
  /// The sessions are read, one after the other.
  case reading
  /// `at` is in milliseconds since 1970 in UTC.
  case finished(ImportSummary, at: Int64)
  /// No record was written; what was stored of the sessions before it stays.
  case failed(ImportFailure, at: Int64)
}

/// What an import has done so far. It is held in memory only.
public struct ImportProgress: Sendable, Equatable {
  /// As it was asked for.
  public let range: TimeRange
  public let phase: ImportPhase
  /// Stored or skipped so far.
  public let sessionsDone: Int
  /// The sessions the range takes, and the entries of the list that could not be read; nil while listing.
  public let sessionsTotal: Int?
  public let sessionsSkipped: Int
  /// Newest first, at most `Self.mostRecent`.
  public let recent: [ImportedSession]
  /// A multiple of 60; nil when no time is given.
  public let secondsLeft: Int?

  public static let mostRecent = 3

  public init(
    range: TimeRange, phase: ImportPhase, sessionsDone: Int, sessionsTotal: Int?, sessionsSkipped: Int,
    recent: [ImportedSession], secondsLeft: Int?
  ) {
    self.range = range
    self.phase = phase
    self.sessionsDone = sessionsDone
    self.sessionsTotal = sessionsTotal
    self.sessionsSkipped = sessionsSkipped
    self.recent = recent
    self.secondsLeft = secondsLeft
  }

  static func listing(_ range: TimeRange) -> ImportProgress {
    ImportProgress(
      range: range, phase: .listing, sessionsDone: 0, sessionsTotal: nil, sessionsSkipped: 0, recent: [],
      secondsLeft: nil)
  }

  /// The same counts in another phase, without a time left.
  func ended(_ phase: ImportPhase) -> ImportProgress {
    ImportProgress(
      range: range, phase: phase, sessionsDone: sessionsDone, sessionsTotal: sessionsTotal,
      sessionsSkipped: sessionsSkipped, recent: recent, secondsLeft: nil)
  }
}

/// "No figure yet" and "no figure any more" are told apart.
public enum TimeLeft: Equatable {
  case notYet
  case seconds(Int)
  case stopped

  public static let fewestSessions = 20
  static let shortestTime: Int64 = 10_000

  /// From the time since the first session was read, divided by the sessions done and multiplied by those left, in whole
  /// minutes upwards. It never rises, and a figure over twice the last one means that the pace is not steady, so none is
  /// given for the rest of the import.
  static func next(done: Int, total: Int, elapsed: Int64, before: TimeLeft) -> TimeLeft {
    guard before != .stopped, done >= fewestSessions, elapsed >= shortestTime else { return before }
    let left = Int64(max(total - done, 0))
    let milliseconds = (elapsed * left + Int64(done) - 1) / Int64(done)
    let figure = Int((milliseconds + 59_999) / 60_000) * 60
    guard case .seconds(let last) = before else { return .seconds(figure) }
    return figure > 2 * last ? .stopped : .seconds(min(figure, last))
  }

  var seconds: Int? {
    if case .seconds(let figure) = self { figure } else { nil }
  }
}
