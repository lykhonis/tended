import Foundation
import Testing
import TrackerCore

@testable import TrackerDevTool

private let zone = TimeZone(identifier: "GMT") ?? .gmt
private let oneDay = TimeRange(start: at("00:00"), end: at("00:00", day: "2026-01-06"))
private let twoDays = TimeRange(start: at("00:00"), end: at("00:00", day: "2026-01-07"))
private let noRunLeftOut =
  "Runs left out of the next lines, because a prompt came while they had no end: 0, with 0.00 h of agent time"
private let noMidnightRun = "Runs that go on over a local midnight: 0, with 0.00 h after it"

private func at(_ time: String, day: String = "2026-01-05") -> Int64 {
  guard let date = try? Date("\(day)T\(time):00Z", strategy: .iso8601) else {
    preconditionFailure("not a time: \(time)")
  }
  return Int64(date.timeIntervalSince1970) * 1000
}

private func clock(_ hour: Int, _ minute: Int) -> String {
  String(format: "%02d:%02d", hour, minute)
}

private func started(_ session: String, _ moment: Int64, id: String? = nil) -> Observation {
  Observation(
    id: id ?? "start-\(session)-\(moment)", source: .server, at: moment, sessionID: session, data: .runStarted)
}

private func ended(_ session: String, _ moment: Int64) -> Observation {
  Observation(
    id: "end-\(session)-\(moment)", source: .server, at: moment, sessionID: session,
    data: .runEnded(outcome: .succeeded))
}

private func alive(_ session: String, _ moment: Int64) -> Observation {
  Observation(id: "alive-\(session)-\(moment)", source: .server, at: moment, sessionID: session, data: .runAlive)
}

private func prompt(_ session: String, _ moment: Int64) -> Observation {
  Observation(
    id: "prompt-\(session)-\(moment)", source: .server, at: moment, sessionID: session,
    data: .promptSent(messageID: "msg-\(session)-\(moment)", automation: false))
}

private func run(_ session: String, from start: String, to end: String) -> [Observation] {
  [started(session, at(start)), ended(session, at(end))]
}

private func spread(
  _ observations: [Observation], leavingOut openRunStarts: Set<String> = [], range: TimeRange = oneDay
) -> ActivitySpread {
  ActivitySpread(
    observations: observations, imports: [], leavingOut: openRunStarts, range: range, timeZone: zone,
    now: range.end)
}

@Suite struct ActivitySpreadTests {
  @Test func threeSessionsThroughOneHalfHourAndOneThroughAnotherGiveTheMinutesAndTheSessions() {
    let observations =
      ["ses-1", "ses-2", "ses-3"].flatMap { run($0, from: "10:00", to: "10:30") }
      + run("ses-4", from: "11:00", to: "11:30")
    #expect(
      spread(observations).lines == [
        noRunLeftOut,
        "Half hours with agent work: 2 on 1 days",
        "Agent minutes in such a half hour: half are at most 30, nine in ten at most 90, the most 90",
        "With the runs left out counted too: nine in ten at most 90, the most 90",
        "Sessions at work in such a half hour: half are at most 1, nine in ten at most 3, the most 3",
        "Half hours with more than 30, 60, 90 and 120 agent minutes: 1, 1, 0 and 0",
        noMidnightRun,
      ])
  }

  @Test func aRunLeftOutFillsNoHalfHourButCountsAmongTheRunsLeftOut() {
    let observations = [
      started("ses-a", at("09:00"), id: "open"), prompt("ses-a", at("15:00")), ended("ses-a", at("15:10")),
    ]
    #expect(
      spread(observations, leavingOut: ["open"]).lines == [
        "Runs left out of the next lines, because a prompt came while they had no end: 1, with 6.17 h of agent time",
        "Half hours with agent work: 0 on 0 days",
        "With the runs left out counted too: nine in ten at most 30, the most 30",
        noMidnightRun,
      ])
  }

  @Test func aRunWhoseStartIsNotLeftOutFillsThirteenHalfHours() {
    let observations = [
      started("ses-a", at("09:00"), id: "open"), prompt("ses-a", at("15:00")), ended("ses-a", at("15:10")),
    ]
    #expect(
      spread(observations).lines == [
        noRunLeftOut,
        "Half hours with agent work: 13 on 1 days",
        "Agent minutes in such a half hour: half are at most 30, nine in ten at most 30, the most 30",
        "With the runs left out counted too: nine in ten at most 30, the most 30",
        "Sessions at work in such a half hour: half are at most 1, nine in ten at most 1, the most 1",
        "Half hours with more than 30, 60, 90 and 120 agent minutes: 0, 0, 0 and 0",
        noMidnightRun,
      ])
  }

  @Test func aRunWithoutAnEndAndWithoutAPromptCountsUpToItsLastSignOfLife() {
    let observations = [
      started("ses-a", at("10:00")), alive("ses-a", at("10:10")), alive("ses-a", at("10:20")),
    ]
    let lines = spread(observations).lines
    #expect(lines[1] == "Half hours with agent work: 1 on 1 days")
    #expect(
      lines[2] == "Agent minutes in such a half hour: half are at most 20, nine in ten at most 20, the most 20")
  }

  @Test func theRanksOfHalfAndNineInTenAreTakenOfTenKnownValues() {
    let observations = (1...10).flatMap { hour in
      run("ses-\(hour)", from: clock(hour, 0), to: clock(hour, hour))
    }
    #expect(
      spread(observations).lines[2]
        == "Agent minutes in such a half hour: half are at most 5, nine in ten at most 9, the most 10")
  }

  @Test func theCountsAboveThirtySixtyNinetyAndOneHundredTwentyAreKept() {
    let observations =
      (1...5).flatMap { run("ses-a\($0)", from: "10:00", to: "10:30") }
      + (1...3).flatMap { run("ses-b\($0)", from: "12:00", to: "12:30") }
      + (1...2).flatMap { run("ses-c\($0)", from: "14:00", to: "14:30") }
      + run("ses-d", from: "16:00", to: "16:30")
    #expect(
      spread(observations).lines[5]
        == "Half hours with more than 30, 60, 90 and 120 agent minutes: 3, 2, 1 and 1")
  }

  @Test func aRunOverMidnightCountsItsTimeAfterMidnight() {
    let observations = [
      started("ses-a", at("23:40")), ended("ses-a", at("00:20", day: "2026-01-06")),
    ]
    #expect(
      spread(observations, range: twoDays).lines.last
        == "Runs that go on over a local midnight: 1, with 0.33 h after it")
  }

  @Test func aRunThatEndsAtMidnightDoesNotGoOnOverIt() {
    let observations = [
      started("ses-a", at("23:40")), ended("ses-a", at("00:00", day: "2026-01-06")),
    ]
    #expect(spread(observations, range: twoDays).lines.last == noMidnightRun)
  }

  @Test func aHistoryWithoutWorkGivesTheFirstSecondAndLastLinesOnly() {
    #expect(
      spread([]).lines == [
        noRunLeftOut,
        "Half hours with agent work: 0 on 0 days",
        noMidnightRun,
      ])
  }
}
