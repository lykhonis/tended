import Foundation
import Testing

@testable import TrackerCore

@Suite struct TrackedDayTests {
  private let gmt = TimeZone(identifier: "GMT") ?? .gmt

  private func activityDay(_ moment: Moment = "12:00") -> ActivityDay {
    ActivityDay(containing: moment.milliseconds, timeZone: gmt)
  }

  private func tracked(_ builder: DayBuilder, now: Moment = "23:00", of moment: Moment = "12:00") -> TrackedDay {
    activityDay(moment).tracked(
      observations: builder.observations, imports: builder.imports, eventLimit: 5, now: now.milliseconds)
  }

  private func halfHour(_ moment: Moment) -> Int {
    activityDay(moment).halfHour(at: moment.milliseconds) ?? -1
  }

  @Test func inputAndAPromptOfTheOwnerInOneMinuteAreOneMinute() {
    var day = DayBuilder()
    day.seen("ses-a", at: "09:00")
    day.input("10:00:20")
    day.prompt("ses-a", at: "10:00:40")
    let own = tracked(day).own
    #expect(own.total == 1)
    #expect(own.minutes[20] == 1)
  }

  @Test func ownerActionsMakeTheirMinuteTheOwners() {
    var day = DayBuilder()
    day.seen("ses-a", at: "08:00")
    day.seen("ses-sub", parent: "ses-a", at: "08:00")
    day.prompt("ses-a", at: "09:00")
    day.wait("ses-a", from: "10:00", until: "10:35")
    day.look("ses-a", at: "11:00")
    day.prompt("ses-orphan", at: "12:00")
    day.prompt("ses-a", at: "13:00", automation: true)
    day.prompt("ses-sub", at: "14:00")
    let own = tracked(day).own
    #expect(own.total == 4)
    #expect(own.minutes[halfHour("09:00")] == 1)
    #expect(own.minutes[halfHour("10:35")] == 1)
    #expect(own.minutes[halfHour("11:00")] == 1)
    #expect(own.minutes[halfHour("12:00")] == 1)
    #expect(own.firstAt == Moment("09:00").milliseconds)
    #expect(own.lastAt == Moment("12:00").milliseconds)
  }

  @Test func theOwnersMinutesAreThoseOfPromptsByHandAnswersAndLookedAtResults() {
    var day = DayBuilder()
    day.seen("ses-a", at: "08:00")
    day.seen("ses-sub", parent: "ses-a", at: "08:00")
    day.prompt("ses-a", at: "09:00")
    day.wait("ses-a", from: "10:00", until: "10:35")
    day.look("ses-a", at: "11:00")
    day.prompt("ses-orphan", at: "12:00")
    day.prompt("ses-a", at: "13:00", automation: true)
    day.prompt("ses-sub", at: "14:00")
    day.wait("ses-sub", request: "req-2", from: "16:00", until: "16:20")
    let expected: [Moment] = ["09:00", "10:35", "11:00", "12:00", "16:20"]
    #expect(tracked(day).own == activityDay().activity(inputMinutes: expected.map(\.milliseconds)))
  }

  @Test func aMorningWithAPromptAndARunHasTheOwnersMinuteAndTheSessions() {
    var day = DayBuilder()
    day.seen("ses-a", at: "08:00")
    day.prompt("ses-a", at: "09:00")
    day.agentRun("ses-a", from: "09:00", until: "09:20")
    let result = tracked(day)
    #expect(result.own.total == 1)
    #expect(result.sessions.map(\.activity.total) == [20])
  }

  @Test func twoSessionsThroughOneHalfHourCountTwice() {
    var day = DayBuilder()
    day.agentRun("ses-a", from: "10:00", until: "10:30")
    day.agentRun("ses-b", from: "10:00", until: "10:30")
    let result = tracked(day)
    #expect(result.agentMinutes[20] == 60)
    #expect(result.agentMinutes.reduce(0, +) == 60)
  }

  @Test func subagentsAtOnceCountOnceInTheirSession() {
    var day = DayBuilder()
    day.seen("ses-a", at: "09:00")
    day.seen("ses-s1", parent: "ses-a", at: "09:00")
    day.seen("ses-s2", parent: "ses-a", at: "09:00")
    day.agentRun("ses-s1", from: "10:00", until: "10:30")
    day.agentRun("ses-s2", from: "10:00", until: "10:30")
    let result = tracked(day)
    #expect(result.sessions.count == 1)
    #expect(result.agentMinutes[20] == 30)
  }

  @Test func theAgentMinutesAreTheSumOfTheSessionsAndEachIsItsWorkInTheDay() {
    var day = DayBuilder()
    day.seen("ses-a", at: "09:00")
    day.seen("ses-s1", parent: "ses-a", at: "09:00")
    day.agentRun("ses-a", from: "09:10", until: "10:20")
    day.agentRun("ses-s1", from: "09:50", until: "11:00")
    day.agentRun("ses-b", from: "10:10", until: "10:40")
    day.agentRun("ses-c", from: "16:00")
    let result = tracked(day, now: "17:00")
    for index in 0..<ActivityDay.halfHours {
      #expect(result.agentMinutes[index] == result.sessions.map { $0.activity.minutes[index] }.reduce(0, +))
    }
    for session in result.sessions {
      #expect(session.activity == activityDay().activity(during: session.live.seenWork))
    }
  }

  @Test func theSessionsAreThoseOfTheEffectiveObservationsInTheirOrder() {
    var day = DayBuilder()
    day.agentRun("ses-a", from: "09:00", until: "09:30")
    day.wait("ses-b", from: "10:00")
    day.agentRun("ses-c", from: "11:00")
    let result = tracked(day, now: "12:00")
    let expected = LiveSession.all(
      observations: Facts.effective(observations: day.observations, imports: day.imports), eventLimit: 5,
      now: Moment("12:00").milliseconds)
    #expect(result.sessions.map(\.live) == expected)
    #expect(result.sessions.map(\.id) == expected.map(\.id))
  }

  @Test func anImportLeavesOutTheLiveRunAndPromptItReturned() {
    var day = DayBuilder()
    day.add(.runStarted, from: .historyImport, session: "ses-a", at: "10:00")
    day.add(.runEnded(outcome: .succeeded), from: .historyImport, session: "ses-a", at: "10:10")
    day.add(
      .promptSent(messageID: "msg-import", automation: false), from: .historyImport, session: "ses-a", at: "10:00")
    day.agentRun("ses-a", from: "11:00", until: "11:30")
    day.prompt("ses-a", at: "11:00")
    let record = ImportRecord(
      range: TimeRange(start: Moment("09:00").milliseconds, end: Moment("12:00").milliseconds), sessionIDs: ["ses-a"])
    let imported = activityDay().tracked(
      observations: day.observations, imports: [record], eventLimit: 5, now: Moment("23:00").milliseconds)
    #expect(imported.sessions.map(\.activity.total) == [10])
    #expect(imported.own.total == 1)
    let live = tracked(day)
    #expect(live.sessions.map(\.activity.total) == [40])
    #expect(live.own.total == 2)
  }

  @Test func aRunThroughMidnightCountsItsPartInTheDay() {
    var day = DayBuilder()
    day.agentRun("ses-a", from: "01-04 23:40", until: "01-05 00:20")
    let result = tracked(day)
    #expect(result.agentMinutes[0] == 20)
    #expect(result.agentMinutes.reduce(0, +) == 20)
  }

  @Test func anObservationAfterNowCountsNowhere() {
    var day = DayBuilder()
    day.seen("ses-a", at: "08:00")
    day.prompt("ses-a", at: "15:00")
    day.input("15:00")
    day.agentRun("ses-a", from: "15:00", until: "15:30")
    let result = tracked(day, now: "14:00")
    #expect(result.own.total == 0)
    #expect(result.agentMinutes.reduce(0, +) == 0)
    #expect(result.agentMilliseconds == 0)
    #expect(result.firstAt == nil && result.lastAt == nil)
  }

  @Test func theWorkInMillisecondsIsExactAndTheEdgesAreTheFirstAndLastMinute() {
    var day = DayBuilder()
    day.seen("ses-a", at: "08:00")
    day.prompt("ses-a", at: "09:00:30")
    day.agentRun("ses-a", from: "10:00:30", until: "10:10:45")
    day.agentRun("ses-b", from: "01-04 23:40:30", until: "01-05 00:20:15")
    let result = tracked(day)
    #expect(result.agentMilliseconds == 615_000 + 1_215_000)
    #expect(result.firstAt == Moment("00:00").milliseconds)
    #expect(result.lastAt == Moment("10:10").milliseconds)
  }

  @Test func theEdgesAreTheOwnersWhenTheyComeFirstAndLast() {
    var day = DayBuilder()
    day.input("08:15:10", "18:45:00")
    day.agentRun("ses-a", from: "10:00", until: "10:10")
    let result = tracked(day)
    #expect(result.firstAt == Moment("08:15").milliseconds)
    #expect(result.lastAt == Moment("18:45").milliseconds)
  }

  @Test func anEmptyDayHasNothing() {
    let result = tracked(DayBuilder())
    #expect(result.own.total == 0)
    #expect(result.sessions.isEmpty)
    #expect(result.agentMinutes == Array(repeating: 0, count: 48))
    #expect(result.agentMilliseconds == 0)
    #expect(result.firstAt == nil && result.lastAt == nil)
    #expect(result.workingSessions == 0 && result.runningSessions == 0 && !result.waitsForOwner)
  }

  @Test func theSessionsAreCountedByWhatTheyDo() {
    var day = DayBuilder()
    day.agentRun("ses-running", from: "11:30")
    day.add(.runAlive, session: "ses-running", at: "11:59")
    day.agentRun("ses-waiting", from: "11:00")
    day.wait("ses-waiting", from: "11:10")
    day.add(.runAlive, session: "ses-waiting", at: "11:59")
    day.agentRun("ses-ended", from: "09:00", until: "09:30")
    day.agentRun("ses-old", from: "01-04 10:00", until: "01-04 10:30")
    let result = tracked(day, now: "12:00")
    #expect(result.sessions.count == 4)
    #expect(result.workingSessions == 3)
    #expect(result.runningSessions == 1)
    #expect(result.waitsForOwner)
  }

  @Test func withoutAWaitNoSessionWaitsForTheOwner() {
    var day = DayBuilder()
    day.agentRun("ses-running", from: "11:30")
    day.add(.runAlive, session: "ses-running", at: "11:59")
    #expect(!tracked(day, now: "12:00").waitsForOwner)
  }

  @Test func theRangeIsTheDaysAndTheMomentsInItAreTheSameDay() {
    let result = tracked(DayBuilder())
    #expect(result.range == activityDay().range)
    #expect(result.isSameDay(at: result.range.start))
    #expect(result.isSameDay(at: result.range.end - 1))
    #expect(!result.isSameDay(at: result.range.end))
    #expect(!result.isSameDay(at: result.range.start - 1))
  }

  @Test func theKindsAreThoseOfALiveSessionAndTheOwnersInputAndLooks() {
    #expect(TrackedDay.kinds == LiveSession.kinds.union([.inputMinute, .resultViewed]))
  }
}
