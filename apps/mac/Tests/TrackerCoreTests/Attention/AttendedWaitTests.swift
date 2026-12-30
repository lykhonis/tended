import Testing
import TrackerCore

@Suite struct AttendedWaitTests {
  /// Client A's session in front with a last input at 10:01.
  private func day(settings: GlobalSettings = .defaults, _ termsOfA: BillingTerms = .defaults) -> DayBuilder {
    var day = SampleRules.day()
    let clients = SampleRules.rules.clients.map { client in
      client.id == "client-a"
        ? ConfigClient(
          id: client.id, name: client.name, archived: false, terms: termsOfA, projects: client.projects,
          folders: client.folders) : client
    }
    day.config = ConfigHistory(versions: [version(1, document(settings: settings, clients), from: "2026-01-01")])
    day.view("ses-a", at: "10:00", id: "view")
    day.input("10:00", "10:01")
    return day
  }

  private func withTheSessionInFront(_ day: DayBuilder) -> [AttentionSegment] {
    var day = day
    day.viewAlive("ses-a", from: "10:01", until: "10:30")
    return day.attention(from: "10:01")
  }

  private func wait(_ start: Moment, _ end: Moment) -> Row {
    .wait(start, end, "ses-a", SampleRules.clientA)
  }

  @Test func itStartsAtTheLastInputAndStopsAtTheEndOfTheRun() {
    var day = day()
    day.agentRun("ses-a", from: "10:00:30", until: "10:05")
    let segments = withTheSessionInFront(day)
    #expect(segments.map(Row.init) == [wait("10:01", "10:05")])
    #expect(segments.map(\.evidence) == [["id-00003", "view", "id-00004", "id-00005"]])
  }

  @Test func itStopsAtTheLimitOfTheClient() {
    var global = day(settings: .attention(wait: 120))
    global.agentRun("ses-a", from: "10:00:30", until: "10:30")
    #expect(withTheSessionInFront(global).rows == [wait("10:01", "10:03")])
    var own = day(settings: .attention(wait: 120), terms(attendedWaitLimitSeconds: 300))
    own.agentRun("ses-a", from: "10:00:30", until: "10:30")
    #expect(withTheSessionInFront(own).rows == [wait("10:01", "10:06")])
    var none = day(terms(attendedWaitLimitSeconds: 0))
    none.agentRun("ses-a", from: "10:00:30", until: "10:30")
    #expect(withTheSessionInFront(none).isEmpty)
  }

  @Test func theLimitCountsFromTheEndOfTheAttentionAlsoWhenTheRunStartsLater() {
    var day = day()
    day.agentRun("ses-a", from: "10:05", until: "10:06")
    day.agentRun("ses-a", from: "10:08", until: "10:30")
    #expect(withTheSessionInFront(day).rows == [wait("10:05", "10:06"), wait("10:08", "10:11")])
  }

  @Test func readingDoesNotMakeTheWaitLonger() {
    var day = day()
    day.response("ses-a", tokens: 3000, at: "10:02")
    day.agentRun("ses-a", from: "10:05", until: "10:30")
    #expect(
      withTheSessionInFront(day).rows == [
        Row("10:02", "10:05", .reading, "ses-a", SampleRules.clientA), wait("10:05", "10:11"),
      ])
  }

  @Test func anyRunOfTheSameClientIsWaitedFor() {
    var day = day()
    day.seen("ses-site", folder: "/work/a/site", at: "09:00")
    day.agentRun("ses-b", from: "10:00:30", until: "10:20")
    #expect(withTheSessionInFront(day).isEmpty)
    day.agentRun("ses-site", from: "10:00:30", until: "10:05")
    #expect(withTheSessionInFront(day).rows == [wait("10:01", "10:05")])
  }

  @Test func ofSeveralRunsOneIsNamedUntilItEnds() {
    var day = day()
    day.agentRun("ses-a", from: "10:00:30", until: "10:03")
    day.agentRun("ses-a", from: "10:04", until: "10:06")
    day.seen("ses-site", folder: "/work/a/site", at: "09:00")
    day.agentRun("ses-site", from: "10:02", until: "10:05")
    let segments = withTheSessionInFront(day)
    #expect(segments.rows == [wait("10:01", "10:06")])
    #expect(segments.map(\.evidence.last) == ["id-00005", "id-00010", "id-00007"])
  }

  @Test func anAutomationRunIsNotWaitedFor() {
    var day = day()
    day.prompt("ses-a", at: "10:00:30", automation: true)
    day.agentRun("ses-a", from: "10:00:30", until: "10:05")
    #expect(withTheSessionInFront(day).isEmpty)
  }

  @Test func whileTheAgentWaitsForTheOwnerThereIsNoWait() {
    var day = day()
    day.agentRun("ses-a", from: "10:00:30", until: "10:08")
    day.wait("ses-a", from: "10:03")
    #expect(withTheSessionInFront(day).rows == [wait("10:01", "10:03")])
  }

  private func dayWithoutClients() -> DayBuilder {
    var day = SampleRules.day()
    day.seen("ses-x", at: "08:00")
    day.seen("ses-child", parent: "ses-x", at: "08:00")
    day.seen("ses-y", at: "08:00")
    day.view("ses-x", at: "10:00")
    day.input("10:00", "10:01")
    return day
  }

  @Test func withoutAClientOnlyTheRunsOfTheSameFamilyAreWaitedFor() {
    var day = dayWithoutClients()
    day.viewAlive("ses-x", from: "10:01", until: "10:10")
    day.agentRun("ses-y", from: "10:00", until: "10:10")
    day.agentRun("ses-child", from: "10:00", until: "10:04")
    #expect(day.attention(from: "10:01").rows == [.wait("10:01", "10:04", "ses-x", .unassigned)])
  }

  @Test func withoutAClientASessionOfTheSameFamilyHasToBeInFront() {
    var day = dayWithoutClients()
    day.agentRun("ses-x", from: "10:00", until: "10:10")
    day.agentRun("ses-y", from: "10:00", until: "10:10")
    day.viewAlive("ses-x", from: "10:01", until: "10:02")
    day.inFront("ses-y", from: "10:03", until: "10:04")
    day.inFront("ses-child", from: "10:05", until: "10:10")
    #expect(
      day.attention(from: "10:01").rows == [
        .wait("10:01", "10:03", "ses-x", .unassigned), .wait("10:05", "10:10", "ses-x", .unassigned),
      ])
  }

  @Test func afterAPinItIsAWaitForThePinnedClientWithoutASession() {
    var day = SampleRules.day()
    day.pin("client-b", at: "09:00", id: "pin")
    day.add(.pinEnded, from: .manual, at: "10:00")
    day.agentRun("ses-b", from: "09:30", until: "10:05")
    day.view("ses-b", at: "09:59", id: "view")
    day.viewAlive("ses-b", from: "10:00", until: "10:05")
    let segments = day.attention(from: "10:00")
    #expect(segments.map(Row.init) == [.wait("10:00", "10:05", nil, SampleRules.clientB)])
    #expect(segments.map(\.evidence) == [["pin", "id-00004", "view"]])
  }

  @Test func afterAnUnlockItGoesOnWithWhatIsLeftOfItsLimit() {
    var day = day()
    day.agentRun("ses-a", from: "10:00:30", until: "10:30")
    day.lock(from: "10:03", until: "10:05")
    #expect(withTheSessionInFront(day).rows == [wait("10:01", "10:03"), wait("10:05", "10:11")])
  }

  @Test func noneStartsAfterACorrectionOfATimeRange() {
    var day = SampleRules.day()
    day.agentRun("ses-b", from: "09:30", until: "12:00")
    day.inFront("ses-b", from: "09:30", until: "12:00")
    day.correct("cor-1", to: "client-b", from: "10:00", until: "11:00", created: "20:00")
    #expect(day.attention().rows == [Row("10:00", "11:00", .correction, nil, SampleRules.clientB)])
  }

  @Test func afterACorrectionOfAMinuteTheWaitBeforeItGoesOn() {
    var day = day()
    day.agentRun("ses-a", from: "10:00:30", until: "10:30")
    day.agentRun("ses-b", from: "10:00:30", until: "10:30")
    day.correct("cor-1", to: "client-b", from: "10:03", until: "10:04", created: "20:00")
    #expect(
      withTheSessionInFront(day).rows == [
        wait("10:01", "10:03"), Row("10:03", "10:04", .correction, nil, SampleRules.clientB), wait("10:04", "10:11"),
      ])
  }

  private func onA(_ start: Moment, _ end: Moment) -> Row {
    Row(start, end, .sessionInFront, "ses-a", SampleRules.clientA)
  }

  private func dayWithAWaitLimitOf15Minutes() -> DayBuilder {
    var day = SampleRules.day()
    let rules = document(settings: .attention(wait: 900), SampleRules.rules.clients)
    day.config = ConfigHistory(versions: [version(1, rules, from: "2026-01-01")])
    return day
  }

  @Test func afterAnotherAppTheWaitGoesOnWithinTheLimitSinceTheLastInput() {
    var day = dayWithAWaitLimitOf15Minutes()
    day.inFront("ses-a", from: "09:00", until: "09:09")
    day.input("09:00", "09:01", "09:02")
    day.prompt("ses-a", at: "09:02")
    day.agentRun("ses-a", from: "09:02", until: "09:50")
    day.view("ses-a", .notFocused, at: "09:10")
    day.input("09:10", "09:11", "09:12")
    day.inFront("ses-a", from: "09:12:05", until: "09:49:05")
    day.input("09:30", "09:31")
    #expect(
      day.attention().rows == [
        onA("09:00", "09:02"), wait("09:02", "09:10"), .elsewhere("09:10", "09:12"), wait("09:12:05", "09:17"),
        onA("09:30", "09:31"), wait("09:31", "09:46"),
      ])
  }

  @Test func attentionOnAnotherClientEndsTheWaitForGood() {
    var day = dayWithAWaitLimitOf15Minutes()
    day.inFront("ses-a", from: "10:00", until: "10:04")
    day.input("10:00", "10:01")
    day.prompt("ses-a", at: "10:01")
    day.agentRun("ses-a", from: "10:01", until: "10:40")
    day.inFront("ses-b", from: "10:05", until: "10:19")
    day.input("10:08", "10:09", "10:10")
    day.prompt("ses-b", at: "10:10")
    day.agentRun("ses-b", from: "10:10", until: "10:14")
    day.response("ses-b", tokens: 2000, at: "10:14")
    day.inFront("ses-a", from: "10:20", until: "10:40")
    day.input("10:25", "10:26")
    #expect(
      day.attention().rows == [
        onA("10:00", "10:01"), wait("10:01", "10:05"),
        Row("10:08", "10:10", .sessionInFront, "ses-b", SampleRules.clientB),
        .wait("10:10", "10:14", "ses-b", SampleRules.clientB),
        Row("10:14", "10:16", .reading, "ses-b", SampleRules.clientB),
        onA("10:25", "10:26"), wait("10:26", "10:40"),
      ])
  }

  private func dayWithTheOtherSessionOfTheClientInFront() -> DayBuilder {
    var day = dayWithAWaitLimitOf15Minutes()
    day.seen("ses-other", folder: "/work/a", at: "08:00")
    day.inFront("ses-a", from: "10:00", until: "10:03")
    day.input("10:00", "10:01")
    day.prompt("ses-a", at: "10:01")
    day.agentRun("ses-a", from: "10:01", until: "10:30")
    day.inFront("ses-other", from: "10:04", until: "10:30")
    return day
  }

  @Test func anotherSessionOfTheClientInFrontKeepsTheWaitOnTheLastAttendedOne() {
    let segments = dayWithTheOtherSessionOfTheClientInFront().attention()
    #expect(segments.rows == [onA("10:00", "10:01"), wait("10:01", "10:16")])
  }

  @Test func whatPutTheOtherSessionInFrontIsNamed() {
    var day = dayWithAWaitLimitOf15Minutes()
    day.seen("ses-other", folder: "/work/a", at: "08:00")
    day.view("ses-a", at: "10:00", id: "view-a")
    day.input("10:00", "10:01")
    day.agentRun("ses-a", from: "10:01", until: "10:03")
    day.view("ses-other", at: "10:02", id: "view-other")
    let inputs = ["id-00004", "id-00005"]
    #expect(
      day.attention(from: "10:01").map(\.evidence) == [
        [inputs[0], "view-a", inputs[1], "id-00006"], [inputs[0], "view-a", inputs[1], "id-00006", "view-other"],
      ])
  }

  @Test func theViewThatBroughtTheSessionBackIsNamed() {
    var day = dayWithAWaitLimitOf15Minutes()
    day.inFront("ses-a", from: "10:00", until: "10:05")
    day.input("10:00", "10:01")
    day.agentRun("ses-a", from: "10:01", until: "10:30")
    day.view("ses-a", .notFocused, at: "10:05:10")
    day.view("ses-a", at: "10:07", id: "view-back")
    day.viewAlive("ses-a", from: "10:08", until: "10:30")
    let segments = day.attention(from: "10:01")
    #expect(segments.rows == [wait("10:01", "10:05:10"), wait("10:07", "10:16")])
    #expect(segments.map { $0.evidence.contains("view-back") } == [false, true])
  }

  @Test func aSessionThatACorrectionGaveToAnotherClientKeepsNoWait() {
    var day = dayWithTheOtherSessionOfTheClientInFront()
    day.correct("cor-1", to: "client-b", session: "ses-other", created: "20:00")
    #expect(day.attention().rows == [onA("10:00", "10:01"), wait("10:01", "10:04")])
  }

  @Test func afterAPinASessionOfItsClientHasToBeInFront() {
    var day = dayWithAWaitLimitOf15Minutes()
    day.pin("client-a", at: "10:00")
    day.input("10:00", "10:01")
    day.add(.pinEnded, from: .manual, at: "10:01")
    day.agentRun("ses-a", from: "10:00:30", until: "10:30")
    let pinned = Row("10:00", "10:01", .pin, nil, SampleRules.clientA)
    #expect(day.attention().rows == [pinned])
    day.inFront("ses-a", from: "10:05", until: "10:30")
    #expect(day.attention().rows == [pinned, .wait("10:05", "10:16", nil, SampleRules.clientA)])
  }

  @Test func withoutATerminalThatReportsItsFocusTheSessionIsInFrontForTheSpanOfTheAction() {
    var day = dayWithAWaitLimitOf15Minutes()
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "10:30")
    day.busy(from: "10:00", until: "10:20")
    #expect(day.attention().rows == [onA("10:00", "10:18"), .elsewhere("10:18", "10:20")])
  }
}
