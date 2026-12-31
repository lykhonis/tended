import Foundation
import TrackerCore

struct ActivitySpread: Equatable {
  private let leftOutRuns: Int
  private let leftOutMilliseconds: Int64
  private let minutes: [Int]
  private let minutesCountingLeftOut: [Int]
  private let sessionsAtWork: [Int]
  private let daysWithWork: Int
  private let midnightRuns: Int
  private let midnightMilliseconds: Int64

  init(
    observations: [Observation], imports: [ImportRecord], leavingOut openRunStarts: Set<String>, range: TimeRange,
    timeZone: TimeZone, now: Int64
  ) {
    let kept = observations.filter { !($0.data.kind == .runStarted && openRunStarts.contains($0.id)) }
    let days = Self.days(in: range, timeZone: timeZone)
    let withAll = days.map { $0.tracked(observations: observations, imports: imports, eventLimit: 0, now: now) }
    let withKept = days.map { $0.tracked(observations: kept, imports: imports, eventLimit: 0, now: now) }

    leftOutRuns = openRunStarts.count
    leftOutMilliseconds = zip(withAll, withKept).reduce(0) { total, pair in
      total + pair.0.agentMilliseconds - pair.1.agentMilliseconds
    }
    minutes = withKept.flatMap(\.agentMinutes).filter { $0 > 0 }
    minutesCountingLeftOut = withAll.flatMap(\.agentMinutes).filter { $0 > 0 }
    sessionsAtWork = withKept.flatMap { day in
      day.agentMinutes.indices.filter { day.agentMinutes[$0] > 0 }.map { index in
        day.sessions.count { $0.activity.minutes[index] > 0 }
      }
    }
    daysWithWork = withKept.count { day in day.agentMinutes.contains { $0 > 0 } }

    let midnights = days.dropFirst().map(\.range.start)
    let afterMidnight = (withKept.first?.sessions ?? []).flatMap(\.live.seenWork).compactMap { stretch in
      midnights.first { stretch.start < $0 && $0 < stretch.end }.map { stretch.end - $0 }
    }
    midnightRuns = afterMidnight.count
    midnightMilliseconds = afterMidnight.reduce(0, +)
  }

  var lines: [String] {
    let leftOut =
      "Runs left out of the next lines, because a prompt came while they had no end: \(leftOutRuns), "
      + "with \(Self.hours(leftOutMilliseconds)) of agent time"
    let work = "Half hours with agent work: \(minutes.count) on \(daysWithWork) days"
    let counted =
      minutesCountingLeftOut.isEmpty
      ? []
      : ["With the runs left out counted too: \(Self.upperEnd(minutesCountingLeftOut))"]
    let midnight =
      "Runs that go on over a local midnight: \(midnightRuns), with \(Self.hours(midnightMilliseconds)) after it"
    guard !minutes.isEmpty else { return [leftOut, work] + counted + [midnight] }
    let over = { (limit: Int) in self.minutes.count { $0 > limit } }
    return [
      leftOut, work,
      "Agent minutes in such a half hour: \(Self.spread(minutes))",
    ] + counted + [
      "Sessions at work in such a half hour: \(Self.spread(sessionsAtWork))",
      "Half hours with more than 30, 60, 90 and 120 agent minutes: "
        + "\(over(30)), \(over(60)), \(over(90)) and \(over(120))",
      midnight,
    ]
  }

  private static func days(in range: TimeRange, timeZone: TimeZone) -> [ActivityDay] {
    var days: [ActivityDay] = []
    var moment = range.start
    while moment < range.end {
      let day = ActivityDay(containing: moment, timeZone: timeZone)
      days.append(day)
      moment = day.range.end
    }
    return days
  }

  private static func hours(_ milliseconds: Int64) -> String {
    Evaluation.hours(TimeRange(start: 0, end: milliseconds).hours)
  }

  private static func spread(_ values: [Int]) -> String {
    "half are at most \(rank(values, tenths: 5)), \(upperEnd(values))"
  }

  private static func upperEnd(_ values: [Int]) -> String {
    "nine in ten at most \(rank(values, tenths: 9)), the most \(rank(values, tenths: 10))"
  }

  private static func rank(_ values: [Int], tenths: Int) -> Int {
    values.sorted()[(values.count * tenths + 9) / 10 - 1]
  }
}
