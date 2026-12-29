import Testing
import TrackerCore

@Suite struct SessionInFrontTests {
  /// The owner at the Mac from 10:00 to 10:30.
  private func day() -> DayBuilder {
    var day = SampleRules.day()
    day.busy(from: "10:00", until: "10:30")
    return day
  }

  private func onA(_ start: Moment, _ end: Moment) -> Row {
    Row(start, end, .sessionInFront, "ses-a", SampleRules.clientA)
  }

  private func onB(_ start: Moment, _ end: Moment) -> Row {
    Row(start, end, .sessionInFront, "ses-b", SampleRules.clientB)
  }

  @Test func aTerminalThatStopsSendingIsNoLongerInFrontAfterTheTimeout() {
    var day = day()
    day.view("ses-a", at: "10:00")
    #expect(day.attention().rows == [onA("10:00", "10:02:30"), .elsewhere("10:02:30", "10:30")])
    day.viewAlive("ses-a", from: "10:01", until: "10:05")
    #expect(day.attention().rows == [onA("10:00", "10:07:30"), .elsewhere("10:07:30", "10:30")])
  }

  @Test func theSignsOfLifeOfATerminalAreNotNamedWhileTheySayTheSame() {
    var day = DayBuilder()
    day.view("ses-a", at: "10:00", id: "view")
    day.viewAlive("ses-a", from: "10:01", until: "10:05")
    day.viewAlive("ses-b", from: "10:06")
    day.input("10:01:10", "10:03", "10:05:30", "10:07")
    #expect(
      day.attention(until: "10:07").map(\.evidence.last) == ["view", "view", "view", "id-00006"])
  }

  @Test func aSignOfLifeForAnotherSessionPutsThatOneInFrontFromItsOwnTime() {
    var day = day()
    day.view("ses-a", at: "10:00")
    day.viewAlive("ses-b", from: "10:01:40", until: "10:29:40")
    #expect(day.attention().rows == [onA("10:00", "10:01:40"), onB("10:01:40", "10:30")])
  }

  @Test func aSignOfLifeAfterALostFocusPutsItsSessionInFrontAgain() {
    var day = day()
    day.view("ses-a", at: "10:00")
    day.view("ses-a", .notFocused, at: "10:01")
    day.viewAlive("ses-a", from: "10:03", until: "10:04")
    #expect(
      day.attention().rows == [
        onA("10:00", "10:01"), .elsewhere("10:01", "10:03"), onA("10:03", "10:06:30"), .elsewhere("10:06:30", "10:30"),
      ])
  }

  @Test func aSignOfLifeWithoutASessionPutsNoneInFront() {
    var day = day()
    day.view("ses-a", at: "10:00")
    day.viewAlive(nil, from: "10:01", until: "10:30")
    #expect(day.attention().rows == [onA("10:00", "10:01"), .elsewhere("10:01", "10:30")])
  }

  @Test func aTerminalWithNoSessionPutsNoneInFrontAlsoDuringTheSpanOfAnEarlierAction() {
    var day = day()
    day.prompt("ses-a", at: "10:00")
    day.inFront(nil, from: "10:01", until: "10:30")
    #expect(day.attention().rows == [onA("10:00", "10:01"), .elsewhere("10:01", "10:30")])
  }

  @Test(arguments: [TerminalFocus.notFocused, .unknown])
  func aTerminalWithoutFocusPutsNoneInFront(focus: TerminalFocus) {
    var day = day()
    day.view("ses-a", focus, at: "10:00")
    #expect(day.attention().rows == [.elsewhere("10:00", "10:30")])
    day.view("ses-a", at: "10:05")
    day.view("ses-a", focus, at: "10:06")
    #expect(
      day.attention().rows == [.elsewhere("10:00", "10:05"), onA("10:05", "10:06"), .elsewhere("10:06", "10:30")])
    day.prompt("ses-a", at: "10:10")
    #expect(
      day.attention(from: "10:06").rows == [
        .elsewhere("10:06", "10:10"), onA("10:10", "10:13"), .elsewhere("10:13", "10:30"),
      ])
  }

  @Test func aClosedTerminalPutsNoneInFront() {
    var day = day()
    day.view("ses-a", at: "10:00")
    day.add(.viewClosed(instanceID: "win-1"), from: .terminal, at: "10:01")
    #expect(day.attention().rows == [onA("10:00", "10:01"), .elsewhere("10:01", "10:30")])
  }

  /// The owner sent a prompt and went to another app.
  @Test func aLostFocusEndsTheSpanOfAnEarlierAction() {
    var day = day()
    day.inFront("ses-a", from: "10:00", until: "10:02")
    day.prompt("ses-a", at: "10:02:10")
    day.view("ses-a", .notFocused, at: "10:03")
    #expect(day.attention().rows == [onA("10:00", "10:03"), .elsewhere("10:03", "10:30")])
  }

  @Test func aLostFocusLeavesWhatAnotherTerminalShows() {
    var day = day()
    day.inFront("ses-b", in: "win-2", from: "10:00", until: "10:30")
    day.view("ses-a", at: "10:02:10")
    day.view("ses-a", .notFocused, at: "10:02:40")
    #expect(day.attention().rows == [onB("10:00", "10:02:10"), onA("10:02:10", "10:02:40"), onB("10:02:40", "10:30")])
  }

  @Test func theMostRecentOfTwoSignalsCounts() {
    var day = day()
    day.view("ses-a", at: "10:00")
    day.view("ses-b", in: "win-2", at: "10:01")
    day.look("ses-a", at: "10:02")
    #expect(
      day.attention(until: "10:05").rows == [onA("10:00", "10:01"), onB("10:01", "10:02"), onA("10:02", "10:05")])
  }

  @Test func ofTwoSignalsInOneMomentTheOneWithTheLaterIdentifierCounts() {
    for (first, second) in [("a", "b"), ("b", "a")] {
      var day = day()
      day.view("ses-a", at: "10:00", id: first)
      day.view("ses-b", in: "win-2", at: "10:00", id: second)
      let expected = second == "b" ? onB("10:00", "10:02:30") : onA("10:00", "10:02:30")
      #expect(day.attention(until: "10:02:30").rows == [expected])
    }
  }

  // MARK: The span of an action

  @Test func withNoRunASessionIsInFrontUntilTheIdleLimitAfterTheAction() {
    var day = day()
    day.prompt("ses-a", at: "10:01")
    day.look("ses-b", at: "10:10")
    #expect(
      day.attention().rows == [
        .elsewhere("10:00", "10:01"), onA("10:01", "10:04"), .elsewhere("10:04", "10:10"), onB("10:10", "10:13"),
        .elsewhere("10:13", "10:30"),
      ])
  }

  /// A live run starts a few milliseconds after its prompt.
  @Test func theRunThatAPromptStartsIsPartOfItsSpan() {
    var day = day()
    day.prompt("ses-a", at: "10:01")
    day.agentRun("ses-a", from: "10:01:02", until: "10:09")
    #expect(day.attention(until: "10:12").rows == [.elsewhere("10:00", "10:01"), onA("10:01", "10:12")])
    #expect(day.attention(from: "10:12").rows == [.elsewhere("10:12", "10:30")])
  }

  @Test func theRunInTheSpanCountsForAtMostTheWaitLimit() {
    var day = day()
    day.prompt("ses-a", at: "10:01")
    day.agentRun("ses-a", from: "10:01", until: "10:14")
    #expect(
      day.attention().rows == [.elsewhere("10:00", "10:01"), onA("10:01", "10:14"), .elsewhere("10:14", "10:30")])
  }

  @Test func onlyAPromptIsFollowedByTheRunItStarts() {
    var day = day()
    day.look("ses-a", at: "10:01")
    day.agentRun("ses-a", from: "10:01:02", until: "10:02")
    day.agentRun("ses-a", from: "10:03", until: "10:09")
    #expect(day.attention(until: "10:04").rows == [.elsewhere("10:00", "10:01"), onA("10:01", "10:04")])
    #expect(
      day.attention(from: "10:04", until: "10:09").rows == [.wait("10:04", "10:09", "ses-a", SampleRules.clientA)])
  }

  @Test func anAnswerIsFollowedByTheRunThatGoesOn() {
    var day = day()
    day.agentRun("ses-a", from: "09:50", until: "10:09")
    day.wait("ses-a", from: "09:52", until: "10:01")
    #expect(day.attention(until: "10:12").rows == [.elsewhere("10:00", "10:01"), onA("10:01", "10:12")])
  }

  @Test func theSpanEndsAfterTheRunHasStoppedToAsk() {
    var day = day()
    day.prompt("ses-a", at: "10:01")
    day.agentRun("ses-a", from: "10:01", until: "10:20")
    day.wait("ses-a", from: "10:03")
    #expect(
      day.attention().rows == [.elsewhere("10:00", "10:01"), onA("10:01", "10:06"), .elsewhere("10:06", "10:30")])
  }

  /// The run of the subagent is cut into two pieces where the turn of the session above it starts.
  @Test func aTurnThatStartsDuringTheRunDoesNotEndIt() {
    var day = day()
    day.seen("ses-child", parent: "ses-a", at: "09:00")
    day.agentRun("ses-child", from: "09:50", until: "10:09")
    day.wait("ses-child", from: "09:52", until: "10:01")
    day.prompt("ses-a", at: "10:02")
    #expect(
      day.attention(until: "10:12").rows == [
        .elsewhere("10:00", "10:01"), Row("10:01", "10:02", .sessionInFront, "ses-child", SampleRules.clientA),
        onA("10:02", "10:05"), Row("10:05", "10:12", .sessionInFront, "ses-child", SampleRules.clientA),
      ])
  }

  @Test func promptsOfAnAutomationAndOfASubagentAreNoActions() {
    var day = day()
    day.seen("ses-child", parent: "ses-a", at: "09:00")
    day.prompt("ses-a", at: "10:01", automation: true)
    day.agentRun("ses-a", from: "10:01", until: "10:20")
    day.prompt("ses-child", at: "10:02")
    #expect(day.attention().rows == [.elsewhere("10:00", "10:30")])
  }

  @Test func aSubagentCanBeInFrontForTheClientOfItsTurn() {
    var day = day()
    day.seen("ses-child", folder: "/work/b", parent: "ses-a", at: "09:00")
    day.wait("ses-child", from: "10:00", until: "10:01")
    #expect(
      day.attention(until: "10:04").rows == [
        .elsewhere("10:00", "10:01"), Row("10:01", "10:04", .sessionInFront, "ses-child", SampleRules.clientA),
      ])
  }

  /// No terminal part all day: the rest of the time at the Mac belongs to nobody.
  @Test func aDayWithoutTerminalDataIsElsewhereOutsideTheSpans() {
    var day = SampleRules.day()
    day.busy(from: "09:00", until: "12:00")
    day.prompt("ses-a", at: "09:30")
    day.agentRun("ses-a", from: "09:30", until: "09:35")
    day.look("ses-b", at: "11:00")
    #expect(
      day.attention().rows == [
        .elsewhere("09:00", "09:30"), onA("09:30", "09:38"), .elsewhere("09:38", "11:00"), onB("11:00", "11:03"),
        .elsewhere("11:03", "12:00"),
      ])
  }
}
