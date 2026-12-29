import Testing
import TrackerCore

@Suite struct FolderRuleTests {
  private func decision(folder: String?, at moment: Moment = "10:00") -> TargetDecision {
    var day = SampleRules.day()
    day.seen("ses-x", folder: folder, title: "Invented", at: "08:00")
    day.prompt("ses-x", at: moment)
    return day.decision("ses-x", at: moment)
  }

  private func ruled(_ target: Target, _ path: String) -> TargetDecision {
    TargetDecision(target: target, automation: false, source: .folderRule(path: path))
  }

  private let unassigned = TargetDecision(target: .unassigned, automation: false, source: .none)

  @Test func theSourceNamesThePathOfTheRule() {
    #expect(decision(folder: "/work/a/other/deep") == ruled(SampleRules.clientA, "/work/a"))
    #expect(decision(folder: "/work/a/site/src") == ruled(SampleRules.website, "/work/a/site"))
    #expect(decision(folder: "/work/a/play/x") == ruled(.ignored, "/work/a/play"))
    #expect(decision(folder: "/work/b") == ruled(SampleRules.clientB, "/work/b"))
  }

  @Test func withoutARuleOrAFolderASessionIsUnassigned() {
    #expect(decision(folder: "/elsewhere") == unassigned)
    #expect(decision(folder: nil) == unassigned)
  }

  @Test func aNestedRuleForTheSameClientIsNamedItself() {
    var day = DayBuilder()
    let folders = ["/work", "/work/a"].map { ConfigFolder(path: $0, projectID: nil) }
    day.config = ConfigHistory(versions: [
      version(1, document([client("client-a", folders: folders)]), from: "2026-01-01")
    ])
    day.seen("ses-x", folder: "/work/a/deep", at: "08:00")
    #expect(day.decision("ses-x", at: "08:00") == ruled(SampleRules.clientA, "/work/a"))
  }

  /// The later version applies from an earlier day, and gives the same path to another client.
  @Test func theRuleOfTheTurnsDayApplies() {
    var day = DayBuilder()
    func rules(_ clientID: String) -> ConfigDocument {
      document([client(clientID, folders: [ConfigFolder(path: "/work/x", projectID: nil)])])
    }
    day.config = ConfigHistory(versions: [
      version(1, rules("client-a"), from: "2026-01-08"), version(2, rules("client-b"), from: "2026-01-06"),
    ])
    day.seen("ses-x", folder: "/work/x", at: "08:00")
    day.prompt("ses-x", at: "23:59:59")
    day.prompt("ses-x", at: "01-06 00:00")
    day.prompt("ses-x", at: "01-08 10:00")
    #expect(day.decision("ses-x", at: "01-05 23:59:59") == unassigned)
    #expect(day.decision("ses-x", at: "01-06 00:00") == ruled(SampleRules.clientB, "/work/x"))
    #expect(day.decision("ses-x", at: "01-08 10:00") == ruled(SampleRules.clientB, "/work/x"))
  }

  @Test func theDayIsTheLocalOneOfTheTurnsStart() {
    var day = DayBuilder()
    day.config = ConfigHistory(versions: [version(1, SampleRules.rules, from: "2026-01-06")])
    day.add(.timezoneChanged(identifier: "Asia/Tokyo"), from: .presence, at: "00:00")
    day.seen("ses-a", folder: "/work/a", at: "08:00")
    day.prompt("ses-a", at: "14:59:59")
    #expect(day.target("ses-a", at: "14:59:59") == .unassigned)
    #expect(day.target("ses-a", at: "20:00") == .unassigned)
    day.prompt("ses-a", at: "15:00")
    #expect(day.target("ses-a", at: "15:00") == SampleRules.clientA)
  }

  @Test func aSessionSeenOnlyAfterTheTurnHasThatFolderForTheTurn() {
    var day = SampleRules.day()
    day.prompt("ses-x", at: "10:00")
    day.seen("ses-x", folder: "/work/b", at: "01-20 10:00")
    #expect(day.target("ses-x", at: "10:00") == SampleRules.clientB)
  }

  @Test func aMovedSessionTakesTheRuleOfItsFolderAtTheTurnsStart() {
    var day = SampleRules.day()
    day.prompt("ses-a", at: "10:00")
    day.seen("ses-a", folder: "/work/b", at: "11:00")
    day.prompt("ses-a", at: "12:00")
    #expect(day.target("ses-a", at: "11:30") == SampleRules.clientA)
    #expect(day.target("ses-a", at: "12:00") == SampleRules.clientB)
  }
}
