import Testing
import TrackerCore

/// Client B was pinned by mistake from 10:00 to 11:00 while the owner worked in a session of client A's folder.
@Suite struct ForgottenPinTests {
  private func day() -> DayBuilder {
    var day = SampleRules.day()
    day.pin("client-b", at: "10:00")
    day.busy(from: "10:00", until: "11:00")
    day.inFront("ses-a", from: "10:10", until: "10:40")
    day.view("ses-a", .notFocused, at: "10:40", id: "out-of-focus")
    day.prompt("ses-a", at: "10:10")
    day.agentRun("ses-a", from: "10:10", until: "10:20")
    day.prompt("ses-a", at: "10:30")
    day.agentRun("ses-a", from: "10:30", until: "11:20")
    day.add(.pinEnded, from: .manual, at: "11:00")
    return day
  }

  private func pinned(_ start: Moment, _ end: Moment) -> Row {
    Row(start, end, .pin, nil, SampleRules.clientB)
  }

  private func onA(_ start: Moment, _ end: Moment) -> Row {
    Row(start, end, .sessionInFront, "ses-a", SampleRules.clientA)
  }

  private func agentTargets(_ day: DayBuilder) -> [Target] {
    day.agentRuns().map(\.target)
  }

  @Test func asRecordedEverythingIsThePinnedClients() {
    #expect(day().attention(until: "11:00").rows == [pinned("10:00", "11:00")])
    #expect(agentTargets(day()) == [SampleRules.clientB, SampleRules.clientB])
  }

  @Test func theSessionMovedToItsClient() {
    var day = day()
    day.correct("cor-1", to: "client-a", session: "ses-a", created: "20:00")
    #expect(
      day.attention(until: "11:00").rows == [
        pinned("10:00", "10:10"), onA("10:10", "10:40"), pinned("10:40", "11:00"),
      ])
    #expect(agentTargets(day) == [SampleRules.clientA, SampleRules.clientA])
  }

  @Test func theSessionWithinATimeRangeMovedToItsClient() {
    var day = day()
    day.correct("cor-1", to: "client-a", session: "ses-a", from: "10:25", until: "10:35", created: "20:00")
    #expect(
      day.attention(until: "11:00").rows == [
        pinned("10:00", "10:30"), onA("10:30", "10:40"), pinned("10:40", "11:00"),
      ])
    #expect(agentTargets(day) == [SampleRules.clientB, SampleRules.clientA])
  }

  @Test func theTimeRangeGivenToTheClient() {
    var day = day()
    day.correct("cor-1", to: "client-a", from: "10:25", until: "10:35", created: "20:00")
    #expect(
      day.attention(until: "11:00").rows == [
        pinned("10:00", "10:25"), Row("10:25", "10:35", .correction, nil, SampleRules.clientA), onA("10:35", "10:40"),
        pinned("10:40", "11:00"),
      ])
    #expect(agentTargets(day) == [SampleRules.clientB, SampleRules.clientA])
    #expect(day.agentRuns().last?.range.end == Moment("11:20").milliseconds)
  }

  @Test func theTimeRangeExcluded() {
    var day = day()
    day.correct("cor-1", to: nil, from: "10:25", until: "10:35", created: "20:00")
    #expect(day.attention(until: "11:00").rows == [pinned("10:00", "10:25"), pinned("10:35", "11:00")])
    #expect(agentTargets(day) == [SampleRules.clientB, SampleRules.clientB])
  }
}
