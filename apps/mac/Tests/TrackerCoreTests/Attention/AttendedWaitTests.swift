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

  private func wait(_ start: Moment, _ end: Moment) -> Row {
    .wait(start, end, "ses-a", SampleRules.clientA)
  }

  @Test func itStartsAtTheLastInputAndStopsAtTheEndOfTheRun() {
    var day = day()
    day.agentRun("ses-a", from: "10:00:30", until: "10:05")
    let segments = day.attention(from: "10:01")
    #expect(segments.map(Row.init) == [wait("10:01", "10:05")])
    #expect(segments.map(\.evidence) == [["id-00003", "view", "id-00004", "id-00005"]])
  }

  @Test func itStopsAtTheLimitOfTheClient() {
    var global = day(settings: .attention(wait: 120))
    global.agentRun("ses-a", from: "10:00:30", until: "10:30")
    #expect(global.attention(from: "10:01").rows == [wait("10:01", "10:03")])
    var own = day(settings: .attention(wait: 120), terms(attendedWaitLimitSeconds: 300))
    own.agentRun("ses-a", from: "10:00:30", until: "10:30")
    #expect(own.attention(from: "10:01").rows == [wait("10:01", "10:06")])
    var none = day(terms(attendedWaitLimitSeconds: 0))
    none.agentRun("ses-a", from: "10:00:30", until: "10:30")
    #expect(none.attention(from: "10:01").isEmpty)
  }

  @Test func theLimitCountsFromTheEndOfTheAttentionAlsoWhenTheRunStartsLater() {
    var day = day()
    day.agentRun("ses-a", from: "10:05", until: "10:06")
    day.agentRun("ses-a", from: "10:08", until: "10:30")
    #expect(day.attention(from: "10:01").rows == [wait("10:05", "10:06"), wait("10:08", "10:11")])
  }

  @Test func readingDoesNotMakeTheWaitLonger() {
    var day = day()
    day.viewAlive("ses-a", from: "10:01", until: "10:30")
    day.response("ses-a", tokens: 3000, at: "10:02")
    day.agentRun("ses-a", from: "10:05", until: "10:30")
    #expect(
      day.attention(from: "10:01").rows == [
        Row("10:02", "10:05", .reading, "ses-a", SampleRules.clientA), wait("10:05", "10:11"),
      ])
  }

  @Test func anyRunOfTheSameClientIsWaitedFor() {
    var day = day()
    day.seen("ses-site", folder: "/work/a/site", at: "09:00")
    day.agentRun("ses-b", from: "10:00:30", until: "10:20")
    #expect(day.attention(from: "10:01").isEmpty)
    day.agentRun("ses-site", from: "10:00:30", until: "10:05")
    #expect(day.attention(from: "10:01").rows == [wait("10:01", "10:05")])
  }

  @Test func ofSeveralRunsOneIsNamedUntilItEnds() {
    var day = day()
    day.agentRun("ses-a", from: "10:00:30", until: "10:03")
    day.agentRun("ses-a", from: "10:04", until: "10:06")
    day.seen("ses-site", folder: "/work/a/site", at: "09:00")
    day.agentRun("ses-site", from: "10:02", until: "10:05")
    let segments = day.attention(from: "10:01")
    #expect(segments.rows == [wait("10:01", "10:06")])
    #expect(segments.map(\.evidence.last) == ["id-00005", "id-00010", "id-00007"])
  }

  @Test func anAutomationRunIsNotWaitedFor() {
    var day = day()
    day.prompt("ses-a", at: "10:00:30", automation: true)
    day.agentRun("ses-a", from: "10:00:30", until: "10:05")
    #expect(day.attention(from: "10:01").isEmpty)
  }

  @Test func whileTheAgentWaitsForTheOwnerThereIsNoWait() {
    var day = day()
    day.agentRun("ses-a", from: "10:00:30", until: "10:08")
    day.wait("ses-a", from: "10:03")
    #expect(day.attention(from: "10:01").rows == [wait("10:01", "10:03")])
  }

  @Test func withoutAClientOnlyTheRunsOfTheSameFamilyAreWaitedFor() {
    var day = SampleRules.day()
    day.seen("ses-x", at: "08:00")
    day.seen("ses-child", parent: "ses-x", at: "08:00")
    day.seen("ses-y", at: "08:00")
    day.view("ses-x", at: "10:00")
    day.input("10:00", "10:01")
    day.agentRun("ses-y", from: "10:00", until: "10:10")
    day.agentRun("ses-child", from: "10:00", until: "10:04")
    #expect(day.attention(from: "10:01").rows == [.wait("10:01", "10:04", "ses-x", .unassigned)])
  }

  @Test func afterAPinItIsAWaitForThePinnedClientWithoutASession() {
    var day = SampleRules.day()
    day.pin("client-b", at: "09:00", id: "pin")
    day.add(.pinEnded, from: .manual, at: "10:00")
    day.agentRun("ses-b", from: "09:30", until: "10:05")
    let segments = day.attention(from: "10:00")
    #expect(segments.map(Row.init) == [.wait("10:00", "10:05", nil, SampleRules.clientB)])
    #expect(segments.map(\.evidence) == [["pin", "id-00004"]])
  }

  @Test func afterAnUnlockItGoesOnWithWhatIsLeftOfItsLimit() {
    var day = day()
    day.agentRun("ses-a", from: "10:00:30", until: "10:30")
    day.lock(from: "10:03", until: "10:05")
    #expect(day.attention(from: "10:01").rows == [wait("10:01", "10:03"), wait("10:05", "10:11")])
  }

  @Test func noneStartsAfterACorrectionOfATimeRange() {
    var day = SampleRules.day()
    day.agentRun("ses-b", from: "09:30", until: "12:00")
    day.correct("cor-1", to: "client-b", from: "10:00", until: "11:00", created: "20:00")
    #expect(day.attention().rows == [Row("10:00", "11:00", .correction, nil, SampleRules.clientB)])
  }

  @Test func afterACorrectionOfAMinuteTheWaitBeforeItGoesOn() {
    var day = day()
    day.agentRun("ses-a", from: "10:00:30", until: "10:30")
    day.agentRun("ses-b", from: "10:00:30", until: "10:30")
    day.correct("cor-1", to: "client-b", from: "10:03", until: "10:04", created: "20:00")
    #expect(
      day.attention(from: "10:01").rows == [
        wait("10:01", "10:03"), Row("10:03", "10:04", .correction, nil, SampleRules.clientB), wait("10:04", "10:11"),
      ])
  }
}
