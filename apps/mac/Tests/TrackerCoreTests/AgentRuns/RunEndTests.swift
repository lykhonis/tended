import Testing
import TrackerCore

@Suite struct RunEndTests {
  @Test func aRunGoesFromItsStartToItsEnd() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00", until: "10:20")
    day.agentRun("ses-b", from: "10:10", until: "10:15")
    #expect(
      day.agentRuns() == [
        AgentRun(
          sessionID: "ses-a", range: stretch("10:00", "10:20"), target: SampleRules.clientA, automation: false,
          evidence: ["id-00002", "id-00003"]),
        AgentRun(
          sessionID: "ses-b", range: stretch("10:10", "10:15"), target: SampleRules.clientB, automation: false,
          evidence: ["id-00004", "id-00005"]),
      ])
  }

  @Test(arguments: [RunOutcome.succeeded, .failed, .interrupted, .unknown])
  func theOutcomeDoesNotMatter(outcome: RunOutcome) {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00", until: "10:20", outcome: outcome)
    #expect(day.agentRuns().map(\.range) == [stretch("10:00", "10:20")])
  }

  @Test func anOpenRunWithAFreshSignOfLifeEndsNow() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00")
    #expect(day.agentRuns(now: "10:02:30").map(\.range) == [stretch("10:00", "10:02:30")])
    day.add(.runAlive, session: "ses-a", at: "10:02")
    #expect(day.agentRuns(now: "10:04:30").map(\.range) == [stretch("10:00", "10:04:30")])
  }

  @Test func anOpenRunWithoutAFreshSignOfLifeEndsAtTheLastOne() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00")
    #expect(day.agentRuns(now: "10:02:31").isEmpty)
    day.add(.runAlive, session: "ses-a", at: "10:01")
    day.add(.runAlive, session: "ses-a", at: "10:02")
    let runs = day.agentRuns(now: "10:04:31")
    #expect(runs.map(\.range) == [stretch("10:00", "10:02")])
    #expect(runs.map(\.evidence) == [["id-00002", "id-00004"]])
  }

  @Test func aNewStartEndsAnOpenRunAtItsLastSignOfLife() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00")
    day.add(.runAlive, session: "ses-a", at: "10:01")
    day.agentRun("ses-a", from: "10:02", until: "10:10")
    #expect(day.agentRuns().map(\.range) == [stretch("10:00", "10:01"), stretch("10:02", "10:10")])
  }

  @Test func aSignOfLifeOrAnEndWithoutAnOpenRunDoesNothing() {
    var day = SampleRules.day()
    day.add(.runAlive, session: "ses-a", at: "09:00")
    day.add(.runEnded(outcome: .succeeded), session: "ses-a", at: "09:30")
    day.agentRun("ses-a", from: "10:00", until: "10:10")
    day.add(.runAlive, session: "ses-a", at: "10:11")
    day.add(.runEnded(outcome: .succeeded), session: "ses-a", at: "10:12")
    #expect(day.agentRuns(now: "10:12").map(\.range) == [stretch("10:00", "10:10")])
  }

  @Test func theSignsOfLifeOfAnotherSessionDoNotCount() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00")
    day.add(.runAlive, session: "ses-b", at: "10:05")
    day.add(.runEnded(outcome: .succeeded), session: "ses-b", at: "10:06")
    #expect(day.agentRuns(now: "10:07").isEmpty)
  }

  @Test func ofAnEndAndAStartInOneMomentTheOrderOfTheIdentifiersDecides() {
    let twoRuns = [stretch("10:00", "10:10"), stretch("10:10", "10:20")]
    for (end, start, expected) in [("a", "b", twoRuns), ("b", "a", [])] {
      var day = SampleRules.day()
      day.agentRun("ses-a", from: "10:00")
      day.add(.runEnded(outcome: .succeeded), session: "ses-a", at: "10:10", id: end)
      day.add(.runStarted, session: "ses-a", at: "10:10", id: start)
      day.add(.runEnded(outcome: .succeeded), session: "ses-a", at: "10:20")
      #expect(day.agentRuns().map(\.range) == expected)
    }
  }

  @Test func whatIsRecordedAfterNowHasNotHappenedYet() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00", until: "10:30")
    day.agentRun("ses-b", from: "10:20", until: "10:30")
    #expect(day.agentRuns(now: "10:02").map(\.range) == [stretch("10:00", "10:02")])
    #expect(day.agentRuns(now: "10:10").isEmpty)
  }

  @Test func onlyWhatLiesInTheRangeIsReturned() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    #expect(day.agentRuns(from: "10:15", until: "10:45").map(\.range) == [stretch("10:15", "10:45")])
    #expect(day.agentRuns(from: "11:00").isEmpty)
    #expect(day.agentRuns(until: "10:00").isEmpty)
  }
}
