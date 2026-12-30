/// Time without a client, of one local day or of several added. The two figures are never added to each other.
public struct UnassignedTime: Sendable, Equatable, Codable {
  /// Attention and attended wait on turns without a client, and time at the Mac with no session in front.
  public let attentionSeconds: Int
  /// Agent runs without a client, those of an automation left out. A moment counts once.
  public let agentSeconds: Int

  public init(attentionSeconds: Int, agentSeconds: Int) {
    self.attentionSeconds = attentionSeconds
    self.agentSeconds = agentSeconds
  }

  /// Each figure added over the days.
  public static func total(_ days: [UnassignedDay]) -> UnassignedTime {
    UnassignedTime(
      attentionSeconds: days.reduce(0) { $0 + $1.time.attentionSeconds },
      agentSeconds: days.reduce(0) { $0 + $1.time.agentSeconds })
  }
}

/// The time without a client on one local day.
public struct UnassignedDay: Sendable, Equatable, Codable {
  public let day: LocalDay
  public let time: UnassignedTime

  public init(day: LocalDay, time: UnassignedTime) {
    self.day = day
    self.time = time
  }

  /// One for each day that has such time, in the order of the days. A moment counts on the day it lies in, so a run is
  /// cut at midnight. Time elsewhere has no client either, so its target says it all.
  static func all(attention: [AttentionSegment], agentRuns: [AgentRun], zones: ZoneHistory) -> [UnassignedDay] {
    var days = LocalDayLookup(zones: zones)
    let running = Stretches<Void>(agentRuns.filter { $0.target == .unassigned && !$0.automation }.map(\.range))
    let attended = days.milliseconds(of: attention.filter { $0.target == .unassigned }.map(\.range))
    let ran = days.milliseconds(of: running.stretches.map(\.range))
    return Set(attended.keys).union(ran.keys).sorted().map { day in
      UnassignedDay(
        day: day,
        time: UnassignedTime(
          attentionSeconds: Int((attended[day] ?? 0) / 1000), agentSeconds: Int((ran[day] ?? 0) / 1000)))
    }
  }
}

extension LocalDayLookup {
  /// How much of the ranges lies in each day.
  fileprivate mutating func milliseconds(of ranges: [TimeRange]) -> [LocalDay: Int64] {
    var byDay: [LocalDay: Int64] = [:]
    for part in ranges.flatMap({ split($0) }) { byDay[part.day, default: 0] += part.range.end - part.range.start }
    return byDay
  }
}
