import Testing
import TrackerCore

@Suite struct RunCutTests {
  private func family() -> DayBuilder {
    var day = SampleRules.day()
    day.seen("ses-child", parent: "ses-a", at: "09:00")
    day.seen("ses-grandchild", parent: "ses-child", at: "09:00")
    for session in ["ses-a", "ses-child", "ses-grandchild", "ses-b"] {
      day.agentRun(session, from: "10:00", until: "11:00")
    }
    return day
  }

  private let whole = [stretch("10:00", "11:00")]

  @Test func aWaitStopsTheWaitingSessionAndEverySessionAboveIt() {
    var day = family()
    day.wait("ses-child", from: "10:10", until: "10:30")
    let runs = day.agentRuns()
    let cut = [stretch("10:00", "10:10"), stretch("10:30", "11:00")]
    #expect(runs.ranges(of: "ses-child") == cut)
    #expect(runs.ranges(of: "ses-a") == cut)
    #expect(runs.ranges(of: "ses-grandchild") == whole)
    #expect(runs.ranges(of: "ses-b") == whole)
  }

  @Test func aWaitReachesTheTopOfTheFamily() {
    var day = family()
    day.wait("ses-grandchild", from: "10:10", until: "10:30")
    #expect(day.agentRuns().ranges(of: "ses-a") == [stretch("10:00", "10:10"), stretch("10:30", "11:00")])
  }

  @Test func aWaitStopsEverySessionOfACircleOfParents() {
    var day = DayBuilder()
    day.seen("ses-x", parent: "ses-y", at: "09:00")
    day.seen("ses-y", parent: "ses-x", at: "09:00")
    day.agentRun("ses-x", from: "10:00", until: "11:00")
    day.agentRun("ses-y", from: "10:00", until: "11:00")
    day.wait("ses-x", from: "10:00", until: "10:30")
    #expect(day.agentRuns().map(\.range) == [stretch("10:30", "11:00"), stretch("10:30", "11:00")])
  }

  @Test func aWaitWithoutAnAnswerEndsAtTheEndOfTheRun() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    day.wait("ses-a", from: "10:10")
    day.agentRun("ses-a", from: "11:30", until: "11:40")
    #expect(day.agentRuns().map(\.range) == [stretch("10:00", "10:10"), stretch("11:30", "11:40")])
  }

  @Test func theSessionsAboveGoOnWhenTheRunOfAWaitWithoutAnAnswerEnds() {
    var day = SampleRules.day()
    day.seen("ses-child", parent: "ses-a", at: "09:00")
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    day.agentRun("ses-child", from: "10:05", until: "10:20")
    day.wait("ses-child", from: "10:10")
    let runs = day.agentRuns()
    #expect(runs.ranges(of: "ses-child") == [stretch("10:05", "10:10")])
    #expect(runs.ranges(of: "ses-a") == [stretch("10:00", "10:10"), stretch("10:20", "11:00")])
  }

  @Test func aWaitWithoutAnAnswerOutsideARecordedRunStopsTheRunAboveForGood() {
    var day = SampleRules.day()
    day.seen("ses-child", parent: "ses-a", at: "09:00")
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    day.wait("ses-child", from: "10:10")
    day.agentRun("ses-a", from: "11:30", until: "11:40")
    #expect(day.agentRuns().map(\.range) == [stretch("10:00", "10:10"), stretch("11:30", "11:40")])
  }

  @Test func onlyTheAnswerToTheSameRequestEndsAWait() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    day.wait("ses-a", request: "req-1", from: "10:10", until: "10:30")
    day.wait("ses-a", request: "req-2", from: "10:15", until: "10:20")
    #expect(day.agentRuns().map(\.range) == [stretch("10:00", "10:10"), stretch("10:30", "11:00")])
  }

  @Test func recordedSleepIsCut() {
    var day = family()
    day.sleep(from: "10:20", until: "10:50")
    let runs = day.agentRuns()
    for session in ["ses-a", "ses-child", "ses-b"] {
      #expect(runs.ranges(of: session) == [stretch("10:00", "10:20"), stretch("10:50", "11:00")])
    }
  }

  @Test func aScreenLockIsNotCut() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    day.add(.screenLocked, from: .presence, at: "10:20")
    day.add(.screenUnlocked, from: .presence, at: "10:50")
    #expect(day.agentRuns().map(\.range) == whole)
  }

  @Test func aLockDuringASleepDoesNotEndIt() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    day.sleep(from: "10:20", until: "10:50")
    day.add(.screenLocked, from: .presence, at: "10:20:01")
    #expect(day.agentRuns().map(\.range) == [stretch("10:00", "10:20"), stretch("10:50", "11:00")])
  }

  @Test func aSleepWithoutAWakeEndsAtTheNextPresenceObservation() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    day.sleep(from: "10:20")
    day.add(.runAlive, session: "ses-a", at: "10:30")
    #expect(day.agentRuns().map(\.range) == [stretch("10:00", "10:20")])
    day.add(.inputMinute(lastInputAt: Moment("10:40:30").milliseconds), from: .presence, at: "10:40")
    #expect(day.agentRuns().map(\.range) == [stretch("10:00", "10:20"), stretch("10:40", "11:00")])
  }

  @Test func aSleepWhoseWakeWasLostEndsAtTheNextPresenceObservationBeforeTheNextSleep() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    day.sleep(from: "10:10")
    day.add(.screenUnlocked, from: .presence, at: "10:20")
    day.sleep(from: "10:30", until: "10:40")
    #expect(
      day.agentRuns().map(\.range) == [
        stretch("10:00", "10:10"), stretch("10:20", "10:30"), stretch("10:40", "11:00"),
      ])
  }

  @Test func theNextSleepCanBeWhatEndsASleepWhoseWakeWasLost() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    day.sleep(from: "10:10")
    day.sleep(from: "10:30", until: "10:40")
    let runs = day.agentRuns()
    #expect(runs.map(\.range) == [stretch("10:00", "10:10"), stretch("10:40", "11:00")])
    #expect(
      runs.map(\.evidence) == [
        ["id-00002", "id-00003"], ["id-00002", "id-00004", "id-00005", "id-00006", "id-00003"],
      ])
  }

  @Test func theDayAfterALostWakeCounts() {
    var day = SampleRules.day()
    day.sleep(from: "22:00")
    for minute in ["01-06 08:00", "01-06 09:30", "01-06 17:00"] as [Moment] {
      day.add(.inputMinute(lastInputAt: minute.milliseconds), from: .presence, at: minute)
    }
    day.agentRun("ses-a", from: "01-06 09:00", until: "01-06 10:00")
    day.sleep(from: "01-06 22:00", until: "01-07 07:00")
    #expect(day.agentRuns().map(\.range) == [stretch("01-06 09:00", "01-06 10:00")])
  }

  @Test func theEvidenceOfAPieceNamesTheCutsBeforeIt() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    day.wait("ses-a", from: "10:10", until: "10:20")
    day.sleep(from: "10:30", until: "10:40")
    day.sleep(from: "12:00", until: "12:10")
    #expect(
      day.agentRuns().map(\.evidence) == [
        ["id-00002", "id-00003"], ["id-00002", "id-00004", "id-00005", "id-00003"],
        ["id-00002", "id-00004", "id-00005", "id-00006", "id-00007", "id-00003"],
      ])
  }

  @Test func aCutAfterTheRangeChangesNothingInIt() {
    var short = SampleRules.day()
    short.agentRun("ses-a", from: "22:00", until: "01-06 05:00")
    var whole = short
    whole.wait("ses-a", from: "01-06 03:00", until: "01-06 03:10")
    whole.sleep(from: "01-06 04:00", until: "01-06 04:10")
    let runs = whole.agentRuns(until: "01-06 00:00")
    #expect(runs.map(\.range) == [stretch("22:00", "01-06 00:00")])
    #expect(runs == short.agentRuns(until: "01-06 00:00"))
  }
}
