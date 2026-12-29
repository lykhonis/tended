import TrackerCore

/// The system tells only how long ago the last input was, so the monitor asks it each time a clock minute ends.
public enum PresenceSampling {
  /// How long after the end of a minute a sample still counts for it.
  public static let toleranceSeconds = 5

  /// The minute that ended last before `now`, in milliseconds since 1970 in UTC, or `nil` when it had no input or the
  /// sample is late. Input after the end of the minute counts for its last millisecond.
  ///
  /// Neither number of seconds counts time asleep, so input from before the last wake has no known time and gives `nil`.
  public static func inputMinute(at now: Int64, secondsSinceInput: Double, secondsSinceWake: Double) -> Observation? {
    let minute = ClockMinute.milliseconds
    let end = now - now % minute
    let start = end - minute
    guard now - end <= Int64(toleranceSeconds) * 1000 else { return nil }
    guard secondsSinceInput < secondsSinceWake else { return nil }
    let sinceInput = (secondsSinceInput * 1000).rounded()
    guard (0...Double(now - start)).contains(sinceInput) else { return nil }
    return Observation(
      id: "input-\(start / minute)", source: .presence, at: start, sessionID: nil,
      data: .inputMinute(lastInputAt: min(now - Int64(sinceInput), end - 1)))
  }
}
