import Foundation
import Testing
import TrackerCore

/// The title of a session that worked for more than one client is on no line.
@Suite struct SharedSessionTests {
  private static let title = "Import the price list"

  /// With a title for `ses-a`, which is in the folder of client A.
  private func day(title: String? = title) -> DayBuilder {
    var day = SampleRules.day()
    day.seen("ses-a", title: title, at: "08:01")
    return day
  }

  /// A prompt at 11:00 that is client A's by the folder, with 20 min of the agent.
  private func thenForA(_ day: DayBuilder) -> DayBuilder {
    var day = day
    day.prompt("ses-a", at: "11:00")
    day.agentRun("ses-a", from: "11:00", until: "11:20")
    return day
  }

  private func unpin(_ day: inout DayBuilder, at moment: Moment) {
    day.add(.pinEnded, from: .manual, at: moment)
  }

  private func shared(
    _ id: String = "ses-a", _ title: String? = title, _ clientIDs: [String] = ["client-a", "client-b"]
  ) -> SharedSession {
    SharedSession(sessionID: id, title: title, clientIDs: clientIDs)
  }

  private func titles(_ result: CalculationResult, _ clientID: String) -> [String] {
    result.lines.filter { $0.clientID == clientID }.flatMap(\.sessionTitles)
  }

  private func expectShared(
    _ day: DayBuilder, from start: Moment = "00:00", clients: [String] = ["client-a", "client-b"]
  ) {
    let result = day.result(from: start)
    #expect(result.sharedSessions == [shared()])
    #expect(result.lines.map(\.clientID) == clients)
    #expect(result.lines.allSatisfy { $0.sessionTitles.isEmpty })
  }

  // MARK: Two clients

  /// From 10 min after the pin, which are a wait, the run is on B's clock with its session.
  @Test func aPinThatTheRunOutlasts() {
    var day = day()
    day.pin("client-b", at: "10:00")
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:55")
    unpin(&day, at: "10:30")
    expectShared(thenForA(day))
  }

  /// B's clock has the pinned time and names no session.
  @Test func aPinThatCoversTheRun() {
    var day = day()
    day.pin("client-b", at: "10:00")
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:20")
    unpin(&day, at: "10:30")
    expectShared(thenForA(day))
  }

  @Test func aTimeRangeGivenToTheOtherClientAfterwards() {
    var day = day()
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:20")
    day.correct("cor-1", to: "client-b", from: "09:55", until: "10:30", created: "20:00")
    expectShared(thenForA(day))
  }

  /// B's line has only the attention that it is given at noon, or B has no line at all.
  @Test func agentTimeThatIsNotBilled() {
    var day = day()
    day.config = ConfigHistory(versions: [
      version(
        1,
        document([
          client("client-a", folders: [ConfigFolder(path: "/work/a", projectID: nil)]),
          client("client-b", terms(agentBilled: false)),
        ]), from: "2026-01-01")
    ])
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:20")
    day.correct("cor-1", to: "client-b", session: "ses-a", from: "09:55", until: "10:30", created: "20:00")
    expectShared(thenForA(day), clients: ["client-a"])
    day.correct("cor-2", to: "client-b", from: "12:00", until: "12:10", created: "20:00")
    expectShared(thenForA(day))
  }

  @Test func aSubagentOfATurnForTheOtherClient() {
    var day = day()
    day.pin("client-b", at: "10:00")
    day.prompt("ses-a", at: "10:00")
    day.seen("ses-child", folder: "/work/a", parent: "ses-a", title: "Search", at: "10:01")
    day.agentRun("ses-child", from: "10:01", until: "10:40")
    unpin(&day, at: "10:30")
    expectShared(thenForA(day))
  }

  /// Its agent time is on no clock.
  @Test func aTurnThatAnAutomationStarted() {
    var day = day()
    day.prompt("ses-a", at: "10:00", automation: true)
    day.agentRun("ses-a", from: "10:00", until: "10:20")
    day.correct("cor-1", to: "client-b", session: "ses-a", from: "09:55", until: "10:30", created: "20:00")
    expectShared(thenForA(day), clients: ["client-a"])
  }

  /// The owner reads in the session while its turn is B's.
  @Test func attentionWithoutARun() {
    var day = day()
    day.prompt("ses-a", at: "10:00")
    day.busy(from: "10:00", until: "10:05")
    day.inFront("ses-a", from: "10:00", until: "10:05")
    day.correct("cor-1", to: "client-b", session: "ses-a", from: "09:55", until: "10:30", created: "20:00")
    expectShared(thenForA(day))
  }

  // MARK: Turns

  /// The prompt is B's, and its run was not recorded.
  @Test func aTurnWithoutARun() {
    var day = day()
    day.pin("client-b", at: "10:00")
    day.prompt("ses-a", at: "10:00")
    unpin(&day, at: "10:30")
    expectShared(thenForA(day))
  }

  /// The run waits for the owner from its start to its end, so no part of it counts.
  @Test func aTurnWhoseRunOnlyWaited() {
    var day = day()
    day.pin("client-b", at: "10:00")
    day.prompt("ses-a", at: "10:00")
    day.wait("ses-a", from: "10:00", until: "10:20")
    day.agentRun("ses-a", from: "10:00", until: "10:20")
    unpin(&day, at: "10:30")
    expectShared(thenForA(day))
  }

  @Test func aTurnThatStartsOutsideTheRangeOrAfterNowDoesNotCount() {
    var day = ordinary()
    day.pin("client-b", at: "10:00")
    day.prompt("ses-a", at: "10:00")
    unpin(&day, at: "10:30")
    let both = thenForA(day)
    #expect(both.result(from: "10:00").sharedSessions == [shared()])
    #expect(both.result(from: "10:01").sharedSessions.isEmpty)
    #expect(titles(both.result(from: "10:01"), "client-a") == [Self.title])
    #expect(both.result(until: "11:00").sharedSessions.isEmpty)
    #expect(both.result(until: "11:01").sharedSessions == [shared()])
    #expect(both.result(now: "10:59").sharedSessions.isEmpty)
  }

  // MARK: The time before the first prompt

  /// Created without a title, as opencode does for a new session. It is named after its first prompt.
  private func ordinary(namedAt named: Moment? = "10:01") -> DayBuilder {
    var day = SampleRules.day()
    day.seen("ses-a", folder: "/work/a", created: "08:00", at: "08:00")
    if let named { day.seen("ses-a", title: Self.title, at: named) }
    return day
  }

  /// The first recorded prompt, at 10:00, and every other one is B's.
  private func onlyForB(_ day: DayBuilder) -> DayBuilder {
    var day = day
    day.pin("client-b", at: "10:00")
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:55")
    unpin(&day, at: "10:30")
    return day
  }

  private func expectOfBAlone(_ day: DayBuilder) {
    #expect(day.result().sharedSessions.isEmpty)
    #expect(titles(day.result(), "client-b") == [Self.title])
  }

  @Test func aNewSessionThatIsNamedAfterItsPromptKeepsItsTitle() {
    expectOfBAlone(onlyForB(ordinary()))
  }

  /// opencode was asked about the session at its first prompt, and it had no title yet.
  @Test func aSessionThatIsFirstSeenWithItsPromptKeepsItsTitle() {
    var day = SampleRules.day()
    day.seen("ses-a", folder: "/work/a", created: "09:59", at: "10:00")
    day.seen("ses-a", folder: "/work/a", title: Self.title, created: "09:59", at: "10:01")
    expectOfBAlone(onlyForB(day))
  }

  /// A fork is named after the session it was made from, and the prompts copied into it are not recorded.
  @Test func aForkThatIsPromptedForTheOtherClient() {
    var day = SampleRules.day()
    day.seen("ses-a", folder: "/work/a", title: Self.title, created: "09:00", at: "09:00")
    expectShared(onlyForB(day), clients: ["client-b"])
  }

  @Test func aForkWhosePromptIsGivenToTheOtherClientAfterwards() {
    var day = SampleRules.day()
    day.seen("ses-a", folder: "/work/a", title: Self.title, created: "09:00", at: "09:00")
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:55")
    #expect(day.result().sharedSessions.isEmpty)
    day.correct("cor-1", to: "client-b", from: "09:55", until: "10:30", created: "20:00")
    expectShared(day, clients: ["client-b"])
  }

  /// The recording began during the run, so it has no start and is no agent run.
  @Test(arguments: [ObservationData.runEnded(outcome: .succeeded), .responseFinished(outputTokens: 100)])
  func aRunBeforeThePromptWhoseStartWasNotRecorded(sign: ObservationData) {
    var day = ordinary()
    day.add(sign, session: "ses-a", at: "09:30")
    #expect(day.result().agentRuns.isEmpty)
    expectShared(onlyForB(day), clients: ["client-b"])
  }

  @Test func aRunBeforeThePromptThatOnlyWaited() {
    var day = ordinary()
    day.wait("ses-a", from: "09:00", until: "09:20")
    day.agentRun("ses-a", from: "09:00", until: "09:20")
    #expect(day.result().agentRuns.isEmpty)
    expectShared(onlyForB(day), clients: ["client-b"])
  }

  @Test func aRunOfASubagentBeforeThePrompt() {
    var day = ordinary()
    day.seen("ses-child", folder: "/work/a", parent: "ses-a", title: "Search", at: "09:00")
    day.add(.runEnded(outcome: .succeeded), session: "ses-child", at: "09:30")
    expectShared(onlyForB(day), clients: ["client-b"])
  }

  /// Nothing says that the session had no title at 10:00: it was never seen without one, it was seen with one in that
  /// moment, or it was named at a time that was not recorded.
  @Test func aTitleThatCannotBePlacedInTimeIsLeftOut() {
    var neverWithout = SampleRules.day()
    neverWithout.seen("ses-a", title: Self.title, at: "10:01")
    expectShared(onlyForB(neverWithout), clients: ["client-b"])
    expectShared(onlyForB(ordinary(namedAt: "10:00")), clients: ["client-b"])
    var unrecorded = ordinary(namedAt: nil)
    unrecorded.seen("ses-a", folder: "/work/a", title: Self.title, created: "08:00", at: "10:01")
    expectShared(onlyForB(unrecorded), clients: ["client-b"])
  }

  /// A session that moves is seen without a title, and that says nothing of its title.
  @Test func aMoveDoesNotShowThatThereWasNoTitle() {
    var day = SampleRules.day()
    day.seen("ses-a", folder: "/work/a", at: "10:00")
    day.seen("ses-a", title: Self.title, at: "10:01")
    expectShared(onlyForB(day), clients: ["client-b"])
  }

  /// It goes on until the first prompt, so it counts where that prompt does, however long ago the session was made.
  @Test func theTimeBeforeTheFirstPromptCountsWithThatPrompt() {
    var day = SampleRules.day()
    day.seen("ses-a", folder: "/work/a", title: Self.title, created: "09:00", at: "09:00")
    let fork = onlyForB(day)
    expectShared(fork, from: "09:50", clients: ["client-b"])
    #expect(fork.result(from: "10:20").sharedSessions.isEmpty)
    #expect(fork.result(until: "10:00").sharedSessions.isEmpty)
    #expect(fork.result(now: "09:59").sharedSessions.isEmpty)
  }

  // MARK: A turn that started before the range

  @Test func aRunThatReachesIntoTheRange() {
    var day = day()
    day.pin("client-b", at: "10:00")
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:55")
    unpin(&day, at: "10:30")
    expectShared(thenForA(day), from: "10:20")
  }

  @Test func aRunOfAnAutomationThatReachesIntoTheRange() {
    var day = day()
    day.prompt("ses-a", at: "10:00", automation: true)
    day.agentRun("ses-a", from: "10:00", until: "10:40")
    day.correct("cor-1", to: "client-b", session: "ses-a", from: "09:55", until: "10:30", created: "20:00")
    expectShared(thenForA(day), from: "10:20", clients: ["client-a"])
  }

  @Test func aRunOfASubagentThatReachesIntoTheRange() {
    var day = day()
    day.pin("client-b", at: "10:00")
    day.prompt("ses-a", at: "10:00")
    day.seen("ses-child", folder: "/work/a", parent: "ses-a", title: "Search", at: "10:01")
    day.agentRun("ses-child", from: "10:01", until: "10:55")
    unpin(&day, at: "10:30")
    expectShared(thenForA(day), from: "10:20")
  }

  @Test func attentionOnATurnThatStartedBeforeTheRange() {
    var day = day()
    day.prompt("ses-a", at: "10:00")
    day.busy(from: "10:00", until: "10:30")
    day.inFront("ses-a", from: "10:00", until: "10:30")
    day.correct("cor-1", to: "client-b", session: "ses-a", from: "09:55", until: "10:30", created: "20:00")
    expectShared(thenForA(day), from: "10:20")
  }

  // MARK: One client

  @Test func aSessionOfOneClientKeepsItsTitle() {
    let result = thenForA(day()).result()
    #expect(result.sharedSessions.isEmpty)
    #expect(titles(result, "client-a") == [Self.title])
  }

  @Test func anotherSessionWithTheSameTitleStillShowsIt() {
    var day = day()
    day.seen("ses-other", folder: "/work/a", title: Self.title, at: "08:02")
    day.prompt("ses-other", at: "12:00")
    day.agentRun("ses-other", from: "12:00", until: "12:20")
    day.pin("client-b", at: "10:00")
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:40")
    unpin(&day, at: "10:30")
    let result = thenForA(day).result()
    #expect(result.sharedSessions == [shared()])
    #expect(titles(result, "client-a") == [Self.title])
    #expect(titles(result, "client-b") == [])
  }

  @Test func workForTheOtherClientOutsideTheRangeDoesNotCount() {
    var day = day()
    day.pin("client-b", at: "10:00")
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:40")
    unpin(&day, at: "10:30")
    let result = thenForA(day).result(from: "10:50")
    #expect(result.sharedSessions.isEmpty)
    #expect(titles(result, "client-a") == [Self.title])
  }

  @Test func pinnedAttentionInWhichNoTurnStartsDoesNotCount() {
    var day = thenForA(day())
    day.pin("client-b", at: "12:00")
    day.busy(from: "12:00", until: "12:20")
    day.inFront("ses-a", from: "12:00", until: "12:20")
    unpin(&day, at: "12:20")
    let result = day.result()
    #expect(result.lines.map(\.clientID) == ["client-a", "client-b"])
    #expect(result.sharedSessions.isEmpty)
    #expect(titles(result, "client-a") == [Self.title])
  }

  /// The first turn has no client, and the second is ignored.
  @Test func timeWithoutAClientDoesNotCount() {
    var day = SampleRules.day()
    day.seen("ses-x", folder: "/elsewhere", title: "Notes", at: "08:00")
    for (start, end) in [("09:00", "09:20"), ("10:00", "10:20"), ("11:00", "11:20")] as [(Moment, Moment)] {
      day.prompt("ses-x", at: start)
      day.agentRun("ses-x", from: start, until: end)
    }
    day.correct("cor-1", to: nil, session: "ses-x", from: "10:00", until: "10:01", created: "20:00")
    day.correct("cor-2", to: "client-a", session: "ses-x", from: "11:00", until: "11:01", created: "20:00")
    let result = day.result()
    #expect(result.agentRuns.map(\.target) == [.unassigned, .ignored, SampleRules.clientA])
    #expect(result.sharedSessions.isEmpty)
    #expect(titles(result, "client-a") == ["Notes"])
  }

  // MARK: The list

  @Test func aSharedSessionWithoutATitleIsListed() {
    var day = day(title: nil)
    day.pin("client-b", at: "10:00")
    day.prompt("ses-a", at: "10:00")
    unpin(&day, at: "10:30")
    #expect(thenForA(day).result().sharedSessions == [shared("ses-a", nil)])
  }

  private func session(_ id: String, parent: String? = nil, title: String? = nil, at moment: Int64) -> SessionInfo {
    SessionInfo(id: id, parentID: parent, topLevelID: parent ?? id, title: title, firstSeenAt: moment, folders: [])
  }

  /// `ses-unseen` is known only as a parent, so it has the time of its first subagent and no title.
  @Test func theyAreOrderedByWhenTheyWereFirstSeen() {
    let sessions = [
      session("ses-late", title: "Late", at: 9), session("ses-b", title: "B", at: 5), session("ses-a", at: 5),
      session("ses-child", parent: "ses-unseen", title: "Child", at: 1),
    ]
    let runs = ["client-c", "client-a", "client-b", "client-a"].flatMap { client in
      sessions.map { SampleClock.ran("10:00", "10:10", SampleClock.on(client), session: $0.id) }
    }
    let clients = ["client-a", "client-b", "client-c"]
    #expect(
      Billing.sharedSessions(attention: [], agentRuns: runs, turns: [], sessions: sessions) == [
        shared("ses-unseen", nil, clients), shared("ses-a", nil, clients), shared("ses-b", "B", clients),
        shared("ses-late", "Late", clients),
      ])
  }

  /// Two projects of a client are one client.
  @Test func attentionRunsAndTurnsCountTogether() {
    let sessions = [session("ses-a", title: "A", at: 1), session("ses-child", parent: "ses-a", at: 2)]
    let attention = [SampleClock.attended("10:00", "10:10", session: "ses-child")]
    let website = SampleClock.on("client-a", "website")
    let runs = [SampleClock.ran("10:00", "10:10", website)]
    #expect(
      Billing.sharedSessions(
        attention: attention, agentRuns: runs, turns: [TurnTarget(sessionID: "ses-a", target: website)],
        sessions: sessions
      ).isEmpty)
    #expect(
      Billing.sharedSessions(
        attention: attention, agentRuns: runs,
        turns: [TurnTarget(sessionID: "ses-a", target: SampleClock.on("client-b"))], sessions: sessions
      ) == [shared("ses-a", "A")])
  }

  /// A saved line keeps its title, and the later one without it is a difference.
  @Test func aTitleThatLeftIsADifference() {
    var time = SampleTime()
    time.add(.agent, seconds: 900, shares: [ProjectShare(projectID: nil, share: 1, sessionIDs: ["ses-a"])])
    let sessions = [session("ses-a", title: "A", at: 1)]
    let before = SampleBilling.lines(time.segments, sessions: sessions)
    let after = SampleBilling.lines(time.segments, sessions: sessions, shared: [shared("ses-a", "A")])
    #expect(before.map(\.sessionTitles) == [["A"]])
    #expect(after.map(\.sessionTitles) == [[]])
    #expect(
      Billing.differences(before: before, after: after) == [
        LineDifference(
          day: "2026-01-05", clientID: "client-a", projectID: nil, before: before.first, after: after.first)
      ])
  }
}
