/// The last input of a minute, and whether the owner stayed at the Mac until the next one.
struct InputMoment {
  let at: Int64
  let observationID: String
  let isPresent: Bool

  /// Each holds until the next input, the last one until `now`. `idleLimit` gives the longest gap that still counts,
  /// in milliseconds, for the input before it.
  static func all(in past: [Observation], now: Int64, idleLimit: (Int64) -> Int64) -> Stretches<InputMoment> {
    let inputs = past.compactMap { observation -> (at: Int64, id: String)? in
      guard case .inputMinute(let at) = observation.data, at <= now else { return nil }
      return (at, observation.id)
    }
    .sorted { ($0.at, $0.id) < ($1.at, $1.id) }
    return Stretches(
      zip(inputs, inputs.dropFirst().map(\.at) + [now]).filter { $0.at < $1 }.map { input, next in
        let isPresent = next - input.at <= idleLimit(input.at)
        return (
          TimeRange(start: input.at, end: next),
          InputMoment(at: input.at, observationID: input.id, isPresent: isPresent)
        )
      })
  }
}

/// When the recorded screen lock and sleep keep the owner from the Mac.
enum Absence {
  /// Takes the observations in their order.
  static func ranges(in past: [Observation], coverage: [TimeRange]) -> [TimeRange] {
    let presence = past.filter { $0.source == .presence }
    return locks(presence, coverage: coverage) + Sleep.all(in: presence).map(\.range)
  }

  /// A lock ends at its unlock, also when the app stopped and ran again in between. When the next lock comes first, or
  /// nothing, the unlock was lost: the lock ends with the run of the app in which it was recorded, or at an unlock
  /// before that.
  private static func locks(_ presence: [Observation], coverage: [TimeRange]) -> [TimeRange] {
    var next: Observation?
    var unlock = Int64.max
    return presence.filter { $0.data == .screenLocked || $0.data == .screenUnlocked }.reversed().compactMap { change in
      defer { next = change }
      guard change.data == .screenLocked else {
        unlock = change.at
        return nil
      }
      if next?.data == .screenUnlocked { return TimeRange(start: change.at, end: unlock) }
      return coverage.endOfAppRun(at: change.at).map { TimeRange(start: change.at, end: min(unlock, $0)) }
    }
  }
}
