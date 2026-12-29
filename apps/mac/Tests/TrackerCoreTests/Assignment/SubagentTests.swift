import Testing
import TrackerCore

@Suite struct SubagentTests {
  /// A session of client A with a turn for the pinned client B from 10:00 to 11:00, and a subagent first seen in it.
  private func day() -> DayBuilder {
    var day = SampleRules.day()
    day.pin("client-b", at: "09:30")
    day.prompt("ses-a", at: "10:00")
    day.add(.pinEnded, from: .manual, at: "10:30")
    day.seen("ses-child", folder: "/work/a/site", parent: "ses-a", at: "10:45")
    day.prompt("ses-a", at: "11:00")
    return day
  }

  @Test func aSubagentKeepsTheClientOfTheTurnItWasFirstSeenIn() {
    var day = day()
    day.prompt("ses-child", at: "11:30")
    day.seen("ses-grandchild", folder: "/work/b", parent: "ses-child", at: "11:45")
    for moment in ["09:00", "10:45", "11:30", "01-09 10:00"] as [Moment] {
      #expect(day.decision("ses-child", at: moment) == day.decision("ses-a", at: "10:45"))
      #expect(day.target("ses-child", at: moment) == SampleRules.clientB)
      #expect(day.target("ses-grandchild", at: moment) == SampleRules.clientA)
    }
  }

  @Test func itMovesWhenThatTurnIsMoved() {
    var day = day()
    day.correct("cor-1", to: "client-a", session: "ses-a", from: "11:00", until: "12:00", created: "20:00")
    #expect(day.target("ses-child", at: "11:30") == SampleRules.clientB)
    day.correct("cor-2", to: "client-a", project: "website", from: "10:00", until: "10:01", created: "21:00")
    #expect(day.target("ses-child", at: "11:30") == SampleRules.website)
  }

  @Test func itIsMarkedWithTheAutomationOfThatTurn() {
    var day = SampleRules.day()
    day.prompt("ses-a", at: "10:00", automation: true)
    day.seen("ses-child", parent: "ses-a", at: "10:00")
    day.prompt("ses-a", at: "11:00")
    #expect(day.decision("ses-child", at: "11:30").automation)
  }

  @Test func theTimeOfItsCreationCountsWhenItWasSeenLater() {
    var day = day()
    day.seen("ses-late", parent: "ses-a", created: "10:20", at: "12:00")
    #expect(day.target("ses-late", at: "12:00") == SampleRules.clientB)
  }

  @Test func aSubagentOfASessionNeverSeenIsUnassignedUntilItIsCorrected() {
    var day = SampleRules.day()
    day.seen("ses-child", folder: "/work/a", parent: "ses-unseen", at: "10:00")
    day.seen("ses-sibling", folder: "/work/a", parent: "ses-unseen", at: "09:00")
    #expect(day.target("ses-child", at: "10:00") == .unassigned)
    day.correct("cor-1", to: "client-b", session: "ses-child", from: "09:00", until: "09:01", created: "20:00")
    #expect(day.target("ses-child", at: "10:00") == SampleRules.clientB)
    #expect(day.target("ses-sibling", at: "10:00") == SampleRules.clientB)
    #expect(day.target("ses-unseen", at: "10:00") == SampleRules.clientB)
  }
}
