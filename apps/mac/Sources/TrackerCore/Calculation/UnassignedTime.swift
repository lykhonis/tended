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

  /// The own ranges as they are, and the agent ranges as one clock, each cut at local midnight and in order.
  static func byDay(own: [TimeRange], agent: [TimeRange], days: inout LocalDayLookup) -> [LocalDay: DayTime] {
    let ownByDay = Dictionary(
      grouping: own.flatMap { days.split($0) }.sorted { $0.range.start < $1.range.start }, by: \.day
    ).mapValues { $0.map(\.range) }
    let agentByDay = Dictionary(
      grouping: oneClock(agent).flatMap { days.split($0) }, by: \.day
    ).mapValues { $0.map(\.range) }
    return Dictionary(
      uniqueKeysWithValues: Set(ownByDay.keys).union(agentByDay.keys).map { day -> (LocalDay, DayTime) in
        let own = ownByDay[day] ?? []
        let agent = agentByDay[day] ?? []
        let time = UnassignedTime(attentionSeconds: seconds(own), agentSeconds: seconds(agent))
        return (day, DayTime(time: time, own: own, agent: agent))
      })
  }

  /// A moment counts once, and ranges that overlap or touch are one.
  private static func oneClock(_ ranges: [TimeRange]) -> [TimeRange] {
    Stretches<Void>(ranges).stretches.map(\.range).reduce(into: []) { joined, range in
      if let last = joined.last, last.end == range.start {
        joined[joined.count - 1] = TimeRange(start: last.start, end: range.end)
      } else {
        joined.append(range)
      }
    }
  }

  private static func seconds(_ ranges: [TimeRange]) -> Int {
    Int(ranges.reduce(Int64(0)) { $0 + $1.end - $1.start } / 1000)
  }
}

/// The time without a client on one local day, with the ranges that make it up.
struct DayTime {
  let time: UnassignedTime
  let own: [TimeRange]
  let agent: [TimeRange]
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
    let byDay = UnassignedTime.byDay(
      own: attention.filter(\.isWithoutClient).map(\.range), agent: agentRuns.filter(\.isWithoutClient).map(\.range),
      days: &days)
    return byDay.sorted { $0.key < $1.key }.map { UnassignedDay(day: $0.key, time: $0.value.time) }
  }
}

extension AttentionSegment {
  /// Whether its time is without a client: its target is `unassigned`.
  var isWithoutClient: Bool { target == .unassigned }
}

extension AgentRun {
  /// Whether its time is without a client: its target is `unassigned` and no automation started it.
  var isWithoutClient: Bool { target == .unassigned && !automation }
}
