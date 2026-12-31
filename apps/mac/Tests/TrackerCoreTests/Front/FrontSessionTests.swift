import Testing
import TrackerCore

@Suite struct FrontSessionTests {
  private func day() -> DayBuilder {
    var day = DayBuilder()
    day.config = ConfigHistory(versions: [version(1, SampleRules.rules, from: "2026-01-01")])
    day.seen("ses-a", folder: "/work/a", title: "Site copy", at: "08:00")
    day.seen("ses-a2", folder: "/work/a", title: "Site layout", at: "08:00")
    day.seen("ses-b", folder: "/work/b", at: "08:00")
    return day
  }

  private func front(_ day: DayBuilder, at moment: Moment) -> FrontSession? {
    Calculation.sessionInFront(day.input(from: "00:00", until: "01-31 00:00"), ownerTurnedAt: moment.milliseconds)
  }

  @Test func aFocusedTerminalWithInputGivesItsSessionWithTheTitle() {
    var day = day()
    day.busy(from: "10:00", until: "10:30")
    day.view("ses-a2", at: "10:00")
    let session = front(day, at: "10:01")
    #expect(session?.sessionID == "ses-a2")
    #expect(session?.title == "Site layout")
  }

  @Test func aSessionBroughtToTheFrontWithoutInputIsInFrontAfterAPromptInAnother() {
    var day = day()
    day.busy(from: "10:00", until: "10:30")
    day.prompt("ses-a", at: "10:00")
    day.view("ses-a2", at: "10:01")
    #expect(front(day, at: "10:02")?.sessionID == "ses-a2")
  }

  @Test func theSessionOfAnAgentRunThatTheOwnerWaitsForStaysInFrontWithoutInput() {
    var day = day()
    day.input("10:00")
    day.view("ses-a", at: "10:00")
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00")
    for alive in ["10:01", "10:02", "10:03"] as [Moment] { day.add(.runAlive, session: "ses-a", at: alive) }
    #expect(front(day, at: "10:03")?.sessionID == "ses-a")
  }

  @Test func aPinDoesNotChangeTheSessionInFront() {
    var day = day()
    day.busy(from: "10:00", until: "10:30")
    day.inFront("ses-a", from: "10:00", until: "10:10")
    day.pin("client-b", at: "10:00")
    #expect(front(day, at: "10:05")?.sessionID == "ses-a")
  }

  @Test func noSessionIsInFrontAfterATerminalLostTheFocusEarlier() {
    var day = day()
    day.busy(from: "10:00", until: "10:30")
    day.view("ses-a", at: "10:00")
    day.view("ses-a", .notFocused, at: "10:10")
    #expect(front(day, at: "10:20") == nil)
  }

  @Test func aFocusedTerminalThatStillGivesSignsOfLifeKeepsItsSessionInFrontWhileTheOwnerIsIdle() {
    var day = day()
    day.input("10:00")
    day.inFront("ses-a", from: "10:00", until: "10:30")
    #expect(front(day, at: "10:25")?.sessionID == "ses-a")
  }

  @Test(arguments: [
    (lostAt: "10:09:57" as Moment, isInFront: false), ("10:09:58", true), ("10:09:59", true), ("10:10:00", true),
    ("10:10:01", true),
  ])
  func aLossOfFocusInTheTwoSecondsBeforeTheMomentIsOurOwnDoing(lostAt: Moment, isInFront: Bool) {
    var day = day()
    day.view("ses-a", at: "10:09")
    day.view("ses-a", .notFocused, at: lostAt)
    #expect((front(day, at: "10:10")?.sessionID == "ses-a") == isInFront)
  }

  @Test func aSubagentSessionInFrontGivesItsTopLevelSessionWithItsTitle() {
    var day = day()
    day.seen("ses-sub", parent: "ses-a", title: "Check links", at: "09:00")
    day.view("ses-sub", at: "10:00")
    let session = front(day, at: "10:01")
    #expect(session?.sessionID == "ses-a")
    #expect(session?.title == "Site copy")
  }

  @Test func aParentThatIsKnownOnlyAfterTheMomentIsNotUsed() {
    var day = DayBuilder()
    day.seen("ses-sub", at: "09:00")
    day.inFront("ses-sub", from: "10:00", until: "10:10")
    day.seen("ses-sub", parent: "ses-a", at: "10:05")
    day.seen("ses-a", title: "Site copy", at: "10:05")
    #expect(front(day, at: "10:01")?.sessionID == "ses-sub")
    #expect(front(day, at: "10:06")?.sessionID == "ses-a")
  }

  @Test func aFocusedTerminalThatShowsNoSessionGivesNone() {
    var day = day()
    day.view("ses-a", at: "10:00")
    day.view(nil, at: "10:01")
    #expect(front(day, at: "10:02") == nil)
  }

  @Test func aLastSignOfLifeOlderThan150SecondsGivesNone() {
    var day = day()
    day.view("ses-a", at: "10:00")
    #expect(front(day, at: "10:02:29")?.sessionID == "ses-a")
    #expect(front(day, at: "10:02:31") == nil)
  }

  @Test func aSessionWithoutAKnownTitleGivesANilTitle() {
    var day = day()
    day.view("ses-b", at: "10:00")
    let session = front(day, at: "10:01")
    #expect(session?.sessionID == "ses-b")
    #expect(session?.title == nil)
  }

  @Test func aTitleToldOnlyAfterTheMomentIsNotKnownAtTheMoment() {
    var day = DayBuilder()
    day.seen("ses-a", at: "09:00")
    day.view("ses-a", at: "10:00")
    day.seen("ses-a", title: "Site copy", at: "10:05")
    #expect(front(day, at: "10:01")?.sessionID == "ses-a")
    #expect(front(day, at: "10:01")?.title == nil)
  }

  @Test func aCorrectionOfTheClientLeavesTheAnswerAsItIs() {
    var day = day()
    day.view("ses-a", at: "10:00")
    let before = front(day, at: "10:01")
    day.correct("cor-1", to: "client-b", session: "ses-a", created: "10:30")
    #expect(front(day, at: "10:01") == before)
    #expect(before?.sessionID == "ses-a")
  }
}
