/// Why an observation is not valid.
public enum ObservationProblem: Error, Equatable {
  case sourceDoesNotGiveKind, missingSession, noSessionFact, timeOutOfRange, countOutOfRange
}

enum ObservationLimits {
  /// Milliseconds since 1970 in UTC, to the end of the year 9999.
  static let time: ClosedRange<Int64> = 0...253_402_300_799_999
  static let count = 0...1_000_000_000
}

extension Observation {
  /// The rules every observation keeps beyond its types. Decoding applies them; whoever builds one calls this before
  /// it is stored.
  public func validate() throws(ObservationProblem) {
    guard data.kind.sources.contains(source) else { throw .sourceDoesNotGiveKind }
    guard sessionID != nil || !data.kind.concernsSession else { throw .missingSession }
    try Self.check(time: at)

    switch data {
    case .sessionSeen(let facts):
      guard facts != SessionFacts() else { throw .noSessionFact }
      if let createdAt = facts.createdAt { try Self.check(time: createdAt) }
    case .resultViewed(let time), .inputMinute(let time):
      try Self.check(time: time)
    case .responseFinished(let count), .spoolDropped(let count, _):
      guard ObservationLimits.count.contains(count) else { throw .countOutOfRange }
    case .sessionRemoved, .promptSent, .runStarted, .runAlive, .runEnded, .ownerAsked, .ownerAnswered, .viewChanged,
      .viewAlive, .viewClosed, .spoolOpened, .spoolClosed, .screenLocked, .screenUnlocked, .systemSlept, .systemWoke,
      .timezoneChanged, .pinStarted, .pinEnded, .pauseStarted, .pauseEnded:
      break
    }
  }

  private static func check(time: Int64) throws(ObservationProblem) {
    guard ObservationLimits.time.contains(time) else { throw .timeOutOfRange }
  }
}
