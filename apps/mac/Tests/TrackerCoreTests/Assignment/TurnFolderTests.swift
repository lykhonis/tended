import Testing

@testable import TrackerCore

@Suite struct TurnFolderTests {
  private func folder(_ day: DayBuilder, _ session: String, at moment: Moment) -> String? {
    day.targets().folder(sessionID: session, at: moment.milliseconds)
  }

  @Test func aSessionSeenInAnotherFolderBetweenItsTurnsHasEachFolderInItsOwnTurn() {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/a", at: "08:00")
    day.prompt("ses-a", at: "10:00")
    day.seen("ses-a", folder: "/work/c", at: "10:50")
    day.prompt("ses-a", at: "11:00")
    #expect(folder(day, "ses-a", at: "10:20") == "/work/a")
    #expect(folder(day, "ses-a", at: "11:30") == "/work/c")
  }

  @Test func aSessionSeenInAnotherFolderInsideATurnKeepsTheFolderOfItsStart() {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/a", at: "08:00")
    day.prompt("ses-a", at: "10:00")
    day.seen("ses-a", folder: "/work/c", at: "10:30")
    day.prompt("ses-a", at: "11:00")
    for moment in ["10:00", "10:15", "10:45"] as [Moment] {
      #expect(folder(day, "ses-a", at: moment) == "/work/a")
    }
    #expect(folder(day, "ses-a", at: "11:00") == "/work/c")
  }

  @Test func aSubagentHasTheFolderOfItsTopLevelTurnInWhichItWasFirstSeen() {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/a", at: "08:00")
    day.prompt("ses-a", at: "10:00")
    day.seen("ses-child", folder: "/work/x", parent: "ses-a", at: "10:45")
    day.seen("ses-a", folder: "/work/c", at: "10:50")
    day.prompt("ses-a", at: "11:00")
    day.seen("ses-child", folder: "/work/y", parent: "ses-a", at: "11:30")
    for moment in ["09:00", "10:45", "11:30", "12:00"] as [Moment] {
      #expect(folder(day, "ses-child", at: moment) == "/work/a")
    }
  }

  @Test func aSubagentOfATopLevelSessionNeverSeenHasNoFolder() {
    var day = DayBuilder()
    day.seen("ses-child", folder: "/work/a", parent: "ses-unseen", at: "10:00")
    #expect(folder(day, "ses-child", at: "10:00") == nil)
    #expect(folder(day, "ses-child", at: "11:00") == nil)
  }

  @Test func aSessionOfWhichNoFolderIsKnownHasNone() {
    var day = DayBuilder()
    day.seen("ses-x", title: "Invented", at: "08:00")
    day.prompt("ses-x", at: "10:00")
    #expect(folder(day, "ses-x", at: "10:00") == nil)
    #expect(folder(day, "ses-x", at: "11:00") == nil)
  }

  @Test func aMomentBeforeTheFirstTurnHasTheFolderAndDecisionOfTheFirstTurn() {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/a", at: "08:00")
    day.prompt("ses-a", at: "10:00")
    #expect(folder(day, "ses-a", at: "07:00") == "/work/a")
    #expect(day.decision("ses-a", at: "07:00") == day.decision("ses-a", at: "08:00"))
  }
}
