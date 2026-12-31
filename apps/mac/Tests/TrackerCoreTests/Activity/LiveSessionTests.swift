import Testing
import TrackerCore

@Suite struct LiveSessionTests {
  private func sessions(_ day: DayBuilder, now: Moment, eventLimit: Int = 20) -> [LiveSession] {
    LiveSession.all(observations: day.observations, eventLimit: eventLimit, now: now.milliseconds)
  }

  private func day() -> DayBuilder {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/shop", title: "Rounding", at: "09:59")
    day.prompt("ses-a", at: "10:00")
    return day
  }

  @Test func aSessionWithoutARunIsNotShown() {
    #expect(sessions(day(), now: "10:01").isEmpty)
  }

  @Test func anOpenRunIsRunningAndItsWorkGoesUpToNow() throws {
    var day = day()
    day.agentRun("ses-a", from: "10:00")
    let session = try #require(sessions(day, now: "10:02").first)
    #expect(session.title == "Rounding" && session.folder == "/work/shop")
    #expect(session.state == .running(since: Moment("10:00").milliseconds))
    #expect(session.seenWork == [stretch("10:00", "10:02")])
  }

  @Test func aRunWithoutASignOfLifeEndedAtTheLastOneAndNobodyKnowsHow() {
    var day = day()
    day.agentRun("ses-a", from: "10:00")
    day.add(.runAlive, session: "ses-a", at: "10:01")
    #expect(sessions(day, now: "10:03:30").map(\.state) == [.running(since: Moment("10:00").milliseconds)])
    #expect(
      sessions(day, now: "10:03:31").map(\.state) == [.ended(at: Moment("10:01").milliseconds, outcome: .unknown)])
  }

  @Test(arguments: [RunOutcome.succeeded, .failed, .interrupted])
  func anEndedRunTellsWhenAndHow(outcome: RunOutcome) {
    var day = day()
    day.agentRun("ses-a", from: "10:00", until: "10:20", outcome: outcome)
    #expect(sessions(day, now: "10:21").map(\.state) == [.ended(at: Moment("10:20").milliseconds, outcome: outcome)])
  }

  @Test func itWaitsFromTheFirstOpenRequestAndRunsAgainAfterTheAnswer() {
    var day = day()
    day.agentRun("ses-a", from: "10:00")
    day.wait("ses-a", request: "one", from: "10:01", until: "10:02")
    day.wait("ses-a", request: "two", from: "10:03")
    day.wait("ses-a", request: "three", from: "10:04")
    day.add(.runAlive, session: "ses-a", at: "10:05")
    let waiting = sessions(day, now: "10:05")
    #expect(waiting.map(\.state) == [.waiting(since: Moment("10:03").milliseconds)])
    #expect(waiting.map(\.seenWork) == [[stretch("10:00", "10:01"), stretch("10:02", "10:03")]])

    day.add(.ownerAnswered(requestID: "two", type: .form), session: "ses-a", at: "10:05")
    day.add(.ownerAnswered(requestID: "three", type: .form), session: "ses-a", at: "10:05")
    #expect(sessions(day, now: "10:06").map(\.state) == [.running(since: Moment("10:00").milliseconds)])
  }

  @Test func aRequestThatWasNeverAnsweredDoesNotOutliveItsRun() {
    var day = day()
    day.agentRun("ses-a", from: "10:00", until: "10:10")
    day.wait("ses-a", from: "10:05")
    #expect(
      sessions(day, now: "10:11").map(\.state) == [.ended(at: Moment("10:10").milliseconds, outcome: .succeeded)])
    day.agentRun("ses-a", from: "10:12")
    #expect(sessions(day, now: "10:13").map(\.state) == [.running(since: Moment("10:12").milliseconds)])
  }

  @Test func subagentsAreBelowTheirSessionAndTheirWaitIsItsWait() throws {
    var day = day()
    day.agentRun("ses-a", from: "10:00")
    day.seen("ses-b", folder: "/work/shop", parent: "ses-a", title: "Search", at: "10:01")
    day.agentRun("ses-b", from: "10:01", until: "10:03")
    day.seen("ses-c", folder: "/work/shop", parent: "ses-b", title: "Read", at: "10:01")
    day.agentRun("ses-c", from: "10:01")
    day.wait("ses-c", from: "10:02")
    for session in ["ses-a", "ses-c"] { day.add(.runAlive, session: session, at: "10:03") }
    let found = sessions(day, now: "10:04")
    #expect(found.map(\.id) == ["ses-a"])
    let session = try #require(found.first)
    #expect(session.state == .waiting(since: Moment("10:02").milliseconds))
    #expect(session.subagents.map(\.title) == ["Read", "Search"])
    #expect(session.subagents.map(\.state.isLive) == [true, false])
  }

  @Test func workAtTheSameTimeCountsOnceAndGoesOnWithTheSubagent() throws {
    var day = day()
    day.agentRun("ses-a", from: "10:00", until: "10:10", outcome: .failed)
    day.seen("ses-b", parent: "ses-a", at: "10:05")
    day.agentRun("ses-b", from: "10:05", until: "10:20")
    day.add(.runAlive, session: "ses-b", at: "10:11")
    day.agentRun("ses-a", from: "11:00", until: "11:01", outcome: .failed)
    let session = try #require(sessions(day, now: "12:00").first)
    #expect(session.seenWork == [stretch("10:00", "10:20"), stretch("11:00", "11:01")])
    #expect(session.state == .ended(at: Moment("11:01").milliseconds, outcome: .failed))
    #expect(sessions(day, now: "10:12").map(\.state.isLive) == [true])
  }

  @Test func aRunIsNotCutAtTheLimitOfWhatIsBilled() {
    var day = day()
    day.agentRun("ses-a", from: "10:00", until: "17:00")
    #expect(sessions(day, now: "18:00").map(\.seenWork) == [[stretch("10:00", "17:00")]])
  }

  @Test func thoseThatWaitComeFirstThenThoseThatRunThenTheLatest() {
    var day = DayBuilder()
    day.agentRun("done-early", from: "09:00", until: "09:10")
    day.agentRun("done-late", from: "09:00", until: "09:30")
    for (session, start) in [("runs-long", "10:00"), ("runs-new", "10:01"), ("waits", "10:00")] as [(String, Moment)] {
      day.agentRun(session, from: start)
    }
    day.wait("waits", from: "10:01")
    let order = ["waits", "runs-new", "runs-long", "done-late", "done-early"]
    #expect(sessions(day, now: "10:02").map(\.id) == order)

    day.add(.runEnded(outcome: .succeeded), session: "runs-long", at: "10:02")
    day.agentRun("runs-long", from: "10:02")
    #expect(sessions(day, now: "10:02:20").map(\.id) == order)
  }

  @Test func theEventsAreTheLastOnesWithTheLatestFirst() throws {
    var day = day()
    day.agentRun("ses-a", from: "10:00:01", until: "10:09")
    day.seen("ses-b", parent: "ses-a", title: "Search", at: "10:01")
    day.prompt("ses-b", at: "10:01")
    day.agentRun("ses-b", from: "10:02", until: "10:03")
    day.wait("ses-a", from: "10:04", until: "10:05")
    day.prompt("ses-a", at: "10:20", automation: true)
    let session = try #require(sessions(day, now: "10:10").first)
    #expect(
      session.events.map(\.what) == [
        .runEnded(.succeeded), .ownerAnswered(.form), .ownerAsked(.form),
        .subagentStarted(id: "ses-b", title: "Search"),
        .runStarted, .ownerPrompted,
      ])
    let last = try #require(sessions(day, now: "10:21", eventLimit: 2).first)
    #expect(last.events.map(\.what) == [.automationPrompted, .runEnded(.succeeded)])
  }

  @Test func aSubagentWithoutARunThatAsksMakesTheSessionWaitFromTheRequest() throws {
    var day = day()
    day.agentRun("ses-a", from: "10:00")
    day.seen("ses-b", parent: "ses-a", title: "Search", at: "10:01")
    day.wait("ses-b", from: "10:02")
    day.add(.runAlive, session: "ses-a", at: "10:03")
    let session = try #require(sessions(day, now: "10:04").first)
    #expect(session.state == .waiting(since: Moment("10:02").milliseconds))
    #expect(session.subagents.map(\.state) == [.waiting(since: Moment("10:02").milliseconds)])
    day.add(.ownerAnswered(requestID: "req-1", type: .form), session: "ses-b", at: "10:04")
    #expect(sessions(day, now: "10:05").map(\.state) == [.running(since: Moment("10:00").milliseconds)])
  }

  @Test func theSleepOfTheMacIsNotSeenWork() throws {
    var day = day()
    day.agentRun("ses-a", from: "10:00")
    day.sleep(from: "10:10", until: "10:20")
    day.add(.runAlive, session: "ses-a", at: "10:29")
    let session = try #require(sessions(day, now: "10:30").first)
    #expect(session.state == .running(since: Moment("10:00").milliseconds))
    #expect(session.seenWork == [stretch("10:00", "10:10"), stretch("10:20", "10:30")])
  }

  @Test func whileItRunsTheWorkedTimeCountsAsIfItHadNeverStopped() throws {
    var day = day()
    day.agentRun("ses-a", from: "09:00", until: "09:20")
    day.agentRun("ses-a", from: "10:00")
    day.seen("ses-b", parent: "ses-a", at: "10:01")
    day.agentRun("ses-b", from: "10:01")
    for session in ["ses-a", "ses-b"] { day.add(.runAlive, session: session, at: "10:04") }
    let session = try #require(sessions(day, now: "10:05").first)
    #expect(session.workedTime == .counting(from: Moment("09:40").milliseconds))
    #expect(session.subagents.map(\.workedTime) == [.counting(from: Moment("10:01").milliseconds)])
  }

  @Test func whileItWaitsAndAfterItsEndTheWorkedTimeIsTheTotalOfTheSeenWork() throws {
    var day = day()
    day.agentRun("ses-a", from: "10:00")
    day.seen("ses-b", parent: "ses-a", at: "10:01")
    day.agentRun("ses-b", from: "10:01", until: "10:03")
    day.wait("ses-a", from: "10:04")
    day.add(.runAlive, session: "ses-a", at: "10:05")
    let waiting = try #require(sessions(day, now: "10:06").first)
    #expect(waiting.workedTime == .total(milliseconds: 4 * 60_000))
    #expect(waiting.subagents.map(\.workedTime) == [.total(milliseconds: 2 * 60_000)])
    day.add(.ownerAnswered(requestID: "req-1", type: .form), session: "ses-a", at: "10:06")
    day.add(.runEnded(outcome: .succeeded), session: "ses-a", at: "10:07")
    #expect(sessions(day, now: "10:30").map(\.workedTime) == [.total(milliseconds: 5 * 60_000)])
  }

  @Test func aSessionThatWasNeverSeenHasNoFolderAndNoTitle() throws {
    var day = DayBuilder()
    day.agentRun("ses-x", from: "10:00", until: "10:05")
    let session = try #require(sessions(day, now: "10:06").first)
    #expect(session.id == "ses-x" && session.folder == nil && session.title == nil)
    #expect(session.state == .ended(at: Moment("10:05").milliseconds, outcome: .succeeded))
  }

  @Test func aSessionWithoutARunOfItsOwnEndsWithItsSubagent() throws {
    var day = day()
    day.seen("ses-b", folder: "/work/shop", parent: "ses-a", title: "Search", at: "10:01")
    day.agentRun("ses-b", from: "10:01", until: "10:03", outcome: .failed)
    let session = try #require(sessions(day, now: "10:04").first)
    #expect(session.id == "ses-a")
    #expect(session.state == .ended(at: Moment("10:03").milliseconds, outcome: .failed))
    #expect(session.seenWork == [stretch("10:01", "10:03")])
  }

  @Test func aSubagentThatAskedBeforeItsRunStartedDoesNotMakeTheSessionWait() throws {
    var day = day()
    day.agentRun("ses-a", from: "10:00")
    day.seen("ses-b", parent: "ses-a", title: "Search", at: "10:01")
    day.wait("ses-b", from: "10:02")
    day.agentRun("ses-b", from: "10:03")
    day.add(.runAlive, session: "ses-a", at: "10:04")
    let session = try #require(sessions(day, now: "10:05").first)
    guard case .running = session.state else {
      Issue.record("the session is \(session.state)")
      return
    }
    guard case .running = try #require(session.subagents.first).state else {
      Issue.record("the subagent is \(session.subagents.map(\.state))")
      return
    }
  }
}
