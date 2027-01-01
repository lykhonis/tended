/// The time without a client of one local day before and after a change.
public struct UnassignedDifference: Sendable, Equatable {
  public let day: LocalDay
  public let before: UnassignedTime
  public let after: UnassignedTime

  public init(day: LocalDay, before: UnassignedTime, after: UnassignedTime) {
    self.day = day
    self.before = before
    self.after = after
  }
}

extension UnassignedDay {
  /// The days on which the time differs, in the order of the days. A day that one list lacks has no time in it.
  public static func differences(before old: [UnassignedDay], after new: [UnassignedDay]) -> [UnassignedDifference] {
    let none = UnassignedTime(attentionSeconds: 0, agentSeconds: 0)
    let oldTimes = Dictionary(old.map { ($0.day, $0.time) }, uniquingKeysWith: { $1 })
    let newTimes = Dictionary(new.map { ($0.day, $0.time) }, uniquingKeysWith: { $1 })
    return Set(oldTimes.keys).union(newTimes.keys).sorted().compactMap { day in
      let (before, after) = (oldTimes[day] ?? none, newTimes[day] ?? none)
      return before == after ? nil : UnassignedDifference(day: day, before: before, after: after)
    }
  }
}

extension [UnassignedDifference] {
  public var before: UnassignedTime { .total(map { UnassignedDay(day: $0.day, time: $0.before) }) }
  public var after: UnassignedTime { .total(map { UnassignedDay(day: $0.day, time: $0.after) }) }
}
