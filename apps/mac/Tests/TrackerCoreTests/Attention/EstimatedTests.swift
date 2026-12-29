import Testing
import TrackerCore

/// Where the app was not running.
@Suite struct EstimatedTests {
  private func day() -> DayBuilder {
    var day = SampleRules.day()
    day.appRuns = []
    return day
  }

  private func onA(_ start: Moment, _ end: Moment) -> Row {
    .estimated(start, end, "ses-a", SampleRules.clientA)
  }

  private func waitForA(_ start: Moment, _ end: Moment) -> Row {
    .wait(start, end, "ses-a", SampleRules.clientA, basis: .estimated)
  }

  @Test func thePartDuringTheRunIsAWaitAndTheRestIsActive() {
    var day = day()
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:05")
    let segments = day.attention()
    #expect(segments.map(Row.init) == [waitForA("10:00", "10:05"), onA("10:05", "10:08")])
    #expect(segments.map(\.evidence) == [["id-00002", "id-00003"], ["id-00002", "id-00003"]])
  }

  @Test func aRunThatStartsAfterItsPromptIsWaitedFor() {
    var day = day()
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00:02", until: "10:05")
    let segments = day.attention()
    #expect(
      segments.map(Row.init) == [onA("10:00", "10:00:02"), waitForA("10:00:02", "10:05"), onA("10:05", "10:08")])
    #expect(segments.first?.evidence == ["id-00002"])
  }

  @Test func aRunThatStartsAfterTheIdleLimitIsNotThatOfThePrompt() {
    var day = day()
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:03", until: "10:05")
    #expect(day.attention().rows == [onA("10:00", "10:03")])
  }

  @Test func theWaitStopsAtTheLimitOfTheClient() {
    var day = day()
    let clientA = client(
      "client-a", terms(attendedWaitLimitSeconds: 120), folders: [ConfigFolder(path: "/work/a", projectID: nil)])
    day.config = ConfigHistory(versions: [version(1, document([clientA]), from: "2026-01-01")])
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    #expect(day.attention().rows == [waitForA("10:00", "10:02"), onA("10:02", "10:05")])
  }

  @Test func theNextActionEndsItForGood() {
    var day = day()
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:09")
    day.look("ses-b", at: "10:01")
    #expect(
      day.attention().rows == [
        waitForA("10:00", "10:01"), .estimated("10:01", "10:04", "ses-b", SampleRules.clientB),
      ])
  }

  @Test func whatTheTerminalShowsAndAnInputChangeNothing() {
    var day = day()
    day.prompt("ses-a", at: "10:00")
    let expected = day.attention()
    day.inFront("ses-b", from: "10:01", until: "10:10")
    day.busy(from: "10:00", until: "10:10")
    #expect(day.attention() == expected)
  }

  @Test func anAutomationRunIsNotWaitedFor() {
    var day = day()
    day.prompt("ses-a", at: "10:00", automation: true)
    day.agentRun("ses-a", from: "10:00", until: "10:20")
    #expect(day.attention().isEmpty)
    day.look("ses-a", at: "10:01")
    #expect(day.attention().rows == [onA("10:01", "10:04")])
  }

  @Test func noPinAppliesThere() {
    var day = day()
    day.appRuns = [DayBuilder.run(from: "09:00", alive: "10:00")]
    day.pin("client-b", at: "09:30")
    day.look("ses-a", at: "10:01")
    #expect(day.attention().rows == [Row("09:30", "10:00", .pin, nil, SampleRules.clientB), onA("10:01", "10:04")])
  }

  @Test func correctionsApplyThereToo() {
    var day = day()
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:05")
    day.correct("cor-1", to: "client-b", from: "10:01", until: "10:02", created: "20:00")
    day.correct("cor-2", to: nil, from: "10:03", until: "10:04", created: "20:00")
    #expect(
      day.attention().rows == [
        waitForA("10:00", "10:01"), Row("10:01", "10:02", .correction, nil, SampleRules.clientB, basis: .estimated),
        waitForA("10:02", "10:03"), waitForA("10:04", "10:05"), onA("10:05", "10:08"),
      ])
    day.correct("cor-3", to: "client-a", project: "website", session: "ses-a", created: "21:00")
    #expect(
      day.attention().rows == [
        .wait("10:00", "10:05", "ses-a", SampleRules.website, basis: .estimated),
        .estimated("10:05", "10:08", "ses-a", SampleRules.website),
      ])
  }

  @Test func atTheStopAndTheStartOfTheAppTheOtherRulesTakeOver() {
    var day = day()
    day.appRuns = [DayBuilder.run(from: "09:00", stopped: "10:02"), DayBuilder.run(from: "10:06", stopped: "18:00")]
    day.busy(from: "09:59", until: "10:02")
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:20")
    day.busy(from: "10:08", until: "10:09")
    #expect(
      day.attention().rows == [
        .elsewhere("09:59", "10:00"), Row("10:00", "10:02", .sessionInFront, "ses-a", SampleRules.clientA),
        waitForA("10:02", "10:06"), .wait("10:06", "10:08", "ses-a", SampleRules.clientA),
        Row("10:08", "10:09", .sessionInFront, "ses-a", SampleRules.clientA),
        .wait("10:09", "10:19", "ses-a", SampleRules.clientA),
      ])
  }

  /// Only the action is known, so the wait goes on for what is left of the limit since then.
  @Test func aWaitAfterTheStartOfTheAppCountsFromTheAction() {
    var day = day()
    day.appRuns = [DayBuilder.run(from: "10:06", stopped: "18:00")]
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:20")
    #expect(
      day.attention().rows == [waitForA("10:00", "10:06"), .wait("10:06", "10:10", "ses-a", SampleRules.clientA)])
  }

  // MARK: Locked or asleep

  /// A prompt at 10:00, a crash at 10:03 and a restart at 10:45, with the agent running all the time.
  private func crashedDay() -> DayBuilder {
    var day = day()
    day.appRuns = [DayBuilder.run(from: "09:00", alive: "10:03"), DayBuilder.run(from: "10:45", stopped: "18:00")]
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    return day
  }

  @Test func aLockThatGoesOnUntilAfterTheRestartGivesNoEstimate() {
    var day = crashedDay()
    #expect(day.attention(from: "10:03").rows == [waitForA("10:03", "10:10"), onA("10:10", "10:13")])
    day.lock(from: "10:01", until: "10:50")
    #expect(day.attention(from: "10:01").isEmpty)
  }

  @Test func afterAnUnlockWithoutTheAppTheEstimateGoesOn() {
    var day = crashedDay()
    day.lock(from: "10:01", until: "10:06")
    #expect(day.attention(from: "10:01").rows == [waitForA("10:06", "10:10"), onA("10:10", "10:13")])
  }

  @Test func aLockWhoseUnlockWasLostDoesNotReachThere() {
    var day = crashedDay()
    day.lock(from: "10:01")
    #expect(day.attention(from: "10:01").rows == [waitForA("10:03", "10:10"), onA("10:10", "10:13")])
  }

  @Test func aSleepGivesNoEstimateUntilItsWakeOrTheNextPresenceObservation() {
    var woken = crashedDay()
    woken.sleep(from: "10:01", until: "10:50")
    #expect(woken.attention(from: "10:01").isEmpty)
    var lost = crashedDay()
    lost.sleep(from: "10:01")
    lost.input("10:46")
    #expect(lost.attention(from: "10:01", until: "10:45").isEmpty)
  }

  @Test func aCorrectionCountsAlsoDuringALock() {
    var day = crashedDay()
    day.lock(from: "10:01", until: "10:50")
    day.correct("cor-1", to: "client-b", from: "10:05", until: "10:20", created: "20:00")
    #expect(
      day.attention(from: "10:01").rows == [
        Row("10:05", "10:20", .correction, nil, SampleRules.clientB, basis: .estimated)
      ])
  }

  // MARK: Paused

  @Test func aPauseGivesNoAttentionWhileAPinIsOnAndTheOwnerTypes() {
    var day = SampleRules.day()
    day.pause(from: "10:00", until: "10:10")
    day.pin("client-b", at: "09:50")
    day.inFront("ses-a", from: "09:50", until: "10:20")
    day.busy(from: "09:50", until: "10:20")
    #expect(day.attention(from: "10:00", until: "10:10").isEmpty)
    #expect(
      day.attention(from: "10:10", until: "10:11").rows == [Row("10:10", "10:11", .pin, nil, SampleRules.clientB)])
  }

  @Test func aPauseGivesNoEstimateAlsoWhenItStartedBeforeTheAppStoppedAndHasNoEnd() {
    var day = day()
    day.appRuns = [DayBuilder.run(from: "09:00", stopped: "10:00")]
    day.prompt("ses-a", at: "01-06 10:00")
    day.agentRun("ses-a", from: "01-06 10:00", until: "01-06 10:05")
    let runs = day.agentRuns()
    #expect(!day.attention().isEmpty)
    day.pause(from: "09:30")
    #expect(day.attention().isEmpty)
    #expect(day.agentRuns() == runs)
    day.add(.pauseEnded, from: .manual, at: "01-06 10:02")
    #expect(day.attention().rows == [waitForA("01-06 10:02", "01-06 10:05"), onA("01-06 10:05", "01-06 10:08")])
  }
}
