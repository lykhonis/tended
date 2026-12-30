import Testing
import TrackerCore

@Suite struct CalculationTests {
  // MARK: Unassigned time

  /// With `ses-x`, whose folder has no rule.
  private func day() -> DayBuilder {
    var day = SampleRules.day()
    day.seen("ses-x", folder: "/elsewhere", title: "Notes", at: "08:00")
    return day
  }

  private func unassigned(on day: LocalDay = "2026-01-05", attention: Int = 0, agent: Int = 0) -> [UnassignedDay] {
    [UnassignedDay(day: day, time: UnassignedTime(attentionSeconds: attention, agentSeconds: agent))]
  }

  /// Present 10:00 to 10:05 with `ses-x` in front, and to 10:07 with no session: 300 s + 120 s.
  @Test func attentionWithoutAClientIsUnassignedAndSoIsTimeWithoutASession() {
    var day = day()
    day.busy(from: "10:00", until: "10:07")
    day.inFront("ses-x", from: "10:00", until: "10:05")
    day.view(nil, at: "10:05", id: "to-the-list")
    day.viewAlive(nil, from: "10:06", until: "10:07")
    #expect(day.result().unassigned == unassigned(attention: 420))
    #expect(day.result().lines.isEmpty)
  }

  /// Present to 10:02, then a wait for the run to 10:06: 120 s + 240 s. The run itself is 360 s.
  @Test func aWaitWithoutAClientIsUnassignedAttention() {
    var day = day()
    day.busy(from: "10:00", until: "10:02")
    day.inFront("ses-x", from: "10:00", until: "10:02")
    day.agentRun("ses-x", from: "10:00", until: "10:06")
    #expect(day.result().unassigned == unassigned(attention: 360, agent: 360))
  }

  /// 10:00 to 10:20 and 10:10 to 10:30 are 30 min together.
  @Test func overlappingRunsWithoutAClientCountOnce() {
    var day = day()
    day.seen("ses-y", folder: "/elsewhere", at: "08:00")
    day.agentRun("ses-x", from: "10:00", until: "10:20")
    day.agentRun("ses-y", from: "10:10", until: "10:30")
    #expect(day.result().unassigned == unassigned(agent: 1800))
  }

  @Test func automationsAndIgnoredTurnsAreNotUnassigned() {
    var day = day()
    day.seen("ses-play", folder: "/work/a/play", at: "08:00")
    day.busy(from: "10:00", until: "10:05")
    day.inFront("ses-play", from: "10:00", until: "10:05")
    day.agentRun("ses-play", from: "10:00", until: "10:20")
    day.prompt("ses-x", at: "11:00", automation: true)
    day.agentRun("ses-x", from: "11:00", until: "11:30")
    #expect(day.result().unassigned.isEmpty)
  }

  /// 23:30 to 00:45: 30 min on the 5th and 45 min on the 6th. The run on the 8th leaves the 7th without a value.
  @Test func aRunAcrossMidnightCountsOnBothDays() {
    var day = day()
    day.agentRun("ses-x", from: "01-08 10:00", until: "01-08 10:10")
    day.agentRun("ses-x", from: "23:30", until: "01-06 00:45")
    #expect(
      day.result().unassigned == unassigned(agent: 1800) + unassigned(on: "2026-01-06", agent: 2700)
        + unassigned(on: "2026-01-08", agent: 600))
  }

  /// In Berlin it is the 6th from 23:00 in GMT, and in New York from 23:30 the 5th again until 05:00. The first run has
  /// 30 min on the 5th, 30 on the 6th and 30 on the 5th, and the second has 30 on the 5th and 10 on the 6th.
  @Test func aDayInTwoPartsHasOneValue() {
    var day = day()
    day.add(.timezoneChanged(identifier: "Europe/Berlin"), from: .presence, at: "08:00")
    day.add(.timezoneChanged(identifier: "America/New_York"), from: .presence, at: "23:30")
    day.agentRun("ses-x", from: "22:30", until: "01-06 00:00")
    day.agentRun("ses-x", from: "01-06 04:30", until: "01-06 05:10")
    #expect(day.result().unassigned == unassigned(agent: 5400) + unassigned(on: "2026-01-06", agent: 2400))
  }

  @Test func eachFigureIsAddedOverTheDays() {
    let days = unassigned(attention: 60, agent: 5) + unassigned(on: "2026-01-06", agent: 7)
    #expect(UnassignedTime.total(days) == UnassignedTime(attentionSeconds: 60, agentSeconds: 12))
    #expect(UnassignedTime.total([]) == UnassignedTime(attentionSeconds: 0, agentSeconds: 0))
  }

  // MARK: Now

  /// Session `ses-a` in front with input up to 10:10.
  private func working(on session: String?) -> DayBuilder {
    var day = day()
    day.busy(from: "10:00", until: "10:10")
    day.inFront(session, from: "10:00", until: "10:10")
    return day
  }

  @Test func nowIsWhatTheOwnerIsOn() {
    #expect(working(on: "ses-a").result(now: "10:11").now == .client(clientID: "client-a", projectID: nil))
    #expect(working(on: "ses-x").result(now: "10:11").now == .unassigned)
    #expect(working(on: nil).result(now: "10:11").now == .unassigned)
    #expect(working(on: "ses-a").result(now: "10:30").now == .idle)
    #expect(DayBuilder().result(now: "10:30").now == .idle)
  }

  @Test func nowIsTheClientTheOwnerWaitsFor() {
    var day = working(on: "ses-a")
    day.agentRun("ses-a", from: "10:09")
    day.add(.runAlive, session: "ses-a", at: "10:15")
    #expect(day.result(now: "10:16").now == .client(clientID: "client-a", projectID: nil))
  }

  @Test func nowNamesTheProjectOfAPin() {
    var day = day()
    day.pin("client-a", project: "website", at: "10:00")
    #expect(day.result(now: "10:30").now == .client(clientID: "client-a", projectID: "website"))
  }

  @Test func nowIsIdleInAnIgnoredFolder() {
    var day = working(on: "ses-play")
    day.seen("ses-play", folder: "/work/a/play", at: "08:00")
    #expect(day.result(now: "10:11").now == .idle)
  }

  @Test func aPauseRanksAboveEverythingElse() {
    var day = day()
    day.pin("client-a", at: "10:00")
    day.pause(from: "10:10", until: "10:20")
    #expect(day.result(now: "10:09").now == .client(clientID: "client-a", projectID: nil))
    #expect(day.result(now: "10:10").now == .paused)
    #expect(day.result(now: "10:21").now == .client(clientID: "client-a", projectID: nil))
  }

  @Test func nowDoesNotDependOnTheRange() {
    let day = working(on: "ses-a")
    let result = day.result(from: "08:00", until: "09:00", now: "10:11")
    #expect(result.now == .client(clientID: "client-a", projectID: nil))
    #expect(result.attention.isEmpty)
  }

  // MARK: The range

  /// The run goes from 10:00 to 11:00, of which 10:30 to 10:45 is asked for: 15 min.
  @Test func onlyWhatLiesInTheRangeIsGiven() {
    var day = day()
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    day.agentRun("ses-x", from: "10:40", until: "11:00")
    day.agentRun("ses-b", from: "12:00", until: "13:00")
    let result = day.result(from: "10:30", until: "10:45")
    #expect(result.agentRuns.map(\.range) == [stretch("10:30", "10:45"), stretch("10:40", "10:45")])
    #expect(result.clock.map(\.range) == [stretch("10:30", "10:45")])
    #expect(result.lines.map(\.agentSeconds) == [900])
    #expect(result.unassigned == unassigned(agent: 300))
    #expect(result.sessions.map(\.id) == ["ses-a", "ses-x"])
  }

  /// Both are cut to 10:30, so the earlier start of the second client says nothing any more.
  @Test func whatWasOnAtTheStartOfTheRangeIsInTheOrderOfItsIdentifiers() {
    var day = day()
    day.agentRun("ses-b", from: "10:00", until: "11:00")
    day.agentRun("ses-a", from: "10:10", until: "11:00")
    let result = day.result(from: "10:30", until: "10:45")
    #expect(result.clock.map(\.clientID) == ["client-a", "client-b"])
    #expect(result.agentRuns.map(\.sessionID) == ["ses-a", "ses-b"])
  }

  @Test func theTopLevelSessionOfASubagentIsGivenToo() {
    var day = day()
    day.seen("ses-child", folder: "/work/a", parent: "ses-a", at: "09:59")
    day.agentRun("ses-child", from: "10:00", until: "10:10")
    #expect(day.result().sessions.map(\.id) == ["ses-a", "ses-child"])
  }

  /// The import has the run from 10:00 to 10:10 and not the live one from 10:20 to 10:30.
  @Test func anImportReplacesTheLiveRunsInItsRange() {
    var day = day()
    day.agentRun("ses-a", from: "10:20", until: "10:30")
    day.add(.runStarted, from: .historyImport, session: "ses-a", at: "10:00")
    day.add(.runEnded(outcome: .unknown), from: .historyImport, session: "ses-a", at: "10:10")
    day.imports = [ImportRecord(range: stretch("00:00", "12:00"), sessionIDs: ["ses-a"])]
    #expect(day.result().lines.map(\.agentSeconds) == [600])
  }

  // MARK: Agent time without the app

  /// The app stops at 10:20 and starts again at 10:30, in a run from 10:00 to 11:00: 10 of 60 min.
  @Test func agentTimeWhileTheAppWasNotRunningIsEstimated() {
    var day = day()
    day.appRuns = [
      DayBuilder.run(from: "08:00", stopped: "10:20"), DayBuilder.run(from: "10:30", stopped: "10:40"),
      DayBuilder.run(from: "10:40", stopped: "12:00"),
    ]
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    let result = day.result()
    #expect(result.lines.map(\.agentSeconds) == [3600])
    #expect(result.lines.map(\.estimatedAgentSeconds) == [600])
    #expect(
      result.clock.map(\.range) == [stretch("10:00", "10:20"), stretch("10:20", "10:30"), stretch("10:30", "11:00")])
    #expect(result.clock.map(\.basis) == [.observed, .estimated, .observed])
  }
}
