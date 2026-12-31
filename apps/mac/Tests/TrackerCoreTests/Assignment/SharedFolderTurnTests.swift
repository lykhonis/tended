import Testing
import TrackerCore

@Suite struct SharedFolderTurnTests {
  private let waiting = TargetDecision(
    target: .unassigned, automation: false, source: .folderRule(path: "/work/a/shared"))

  private static let rules = document(
    [client("client-a", folders: [ConfigFolder(path: "/work/a", projectID: nil)]), client("client-b")],
    sharedFolders: ["/work/a/shared"])

  private func day() -> DayBuilder {
    var day = DayBuilder()
    day.config = ConfigHistory(versions: [version(1, Self.rules, from: "2026-01-01")])
    day.seen("ses-x", folder: "/work/a/shared/app", at: "08:00")
    return day
  }

  @Test func aTurnInASharedFolderHasNoClientAndNamesTheRule() {
    var day = day()
    day.prompt("ses-x", at: "10:00")
    #expect(day.decision("ses-x", at: "08:00") == waiting)
    #expect(day.decision("ses-x", at: "10:00") == waiting)
  }

  @Test func aPinAtItsStartDecides() {
    var day = day()
    day.pin("client-b", at: "10:00", id: "pin-b")
    day.prompt("ses-x", at: "10:00")
    day.add(.pinEnded, from: .manual, at: "10:30")
    day.prompt("ses-x", at: "11:00")
    let pinned = TargetDecision(
      target: SampleRules.clientB, automation: false, source: .pin(observationID: "pin-b"))
    #expect(day.decision("ses-x", at: "10:00") == pinned)
    #expect(day.decision("ses-x", at: "10:45") == pinned)
    #expect(day.decision("ses-x", at: "11:00") == waiting)
  }

  @Test func aCorrectionOfTheSessionGivesAllItsTurnsToItsClient() {
    var day = day()
    day.prompt("ses-x", at: "10:00")
    day.correct("cor-1", to: "client-a", session: "ses-x", created: "20:00")
    #expect(day.target("ses-x", at: "08:00") == SampleRules.clientA)
    #expect(day.target("ses-x", at: "10:00") == SampleRules.clientA)
  }

  @Test func aCorrectionOfTheSessionInARangeGivesTheTurnsThatStartInIt() {
    var day = day()
    for moment in ["10:00", "11:00", "12:00"] as [Moment] { day.prompt("ses-x", at: moment) }
    day.correct("cor-1", to: "client-b", session: "ses-x", from: "11:00", until: "12:00", created: "20:00")
    #expect(day.decision("ses-x", at: "10:00") == waiting)
    #expect(day.target("ses-x", at: "11:00") == SampleRules.clientB)
    #expect(day.decision("ses-x", at: "12:00") == waiting)
  }

  @Test func anAutomationsTurnHasNoClientWhileOneIsPinned() {
    var day = day()
    day.pin("client-b", at: "09:00")
    day.prompt("ses-x", at: "10:00", automation: true)
    #expect(
      day.decision("ses-x", at: "10:00")
        == TargetDecision(target: .unassigned, automation: true, source: .folderRule(path: "/work/a/shared")))
  }

  @Test func aTurnThatStartedBeforeTheFolderWasSharedKeepsItsClientAfterMidnight() {
    var day = day()
    let before = document([client("client-a", folders: [ConfigFolder(path: "/work/a", projectID: nil)])])
    day.config = ConfigHistory(versions: [
      version(1, before, from: "2026-01-01"), version(2, Self.rules, from: "2026-01-06"),
    ])
    day.prompt("ses-x", at: "23:50")
    day.prompt("ses-x", at: "01-06 00:30")
    #expect(day.target("ses-x", at: "23:50") == SampleRules.clientA)
    #expect(day.target("ses-x", at: "01-06 00:29") == SampleRules.clientA)
    #expect(day.decision("ses-x", at: "01-06 00:30") == waiting)
  }
}
