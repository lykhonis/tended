import Testing
import TrackerCore

@Suite struct TurnTests {
  @Test func aTurnLastsUntilTheNextPrompt() {
    var day = SampleRules.day()
    day.prompt("ses-a", at: "10:00")
    day.pin("client-b", at: "10:30")
    day.prompt("ses-a", at: "11:00")
    #expect(day.target("ses-a", at: "10:59:59") == SampleRules.clientA)
    #expect(day.target("ses-a", at: "11:00") == SampleRules.clientB)
    #expect(day.target("ses-a", at: "01-09 00:00") == SampleRules.clientB)
  }

  @Test func theBoundariesAreTheStartsOfTheTurns() {
    var day = SampleRules.day()
    day.prompt("ses-a", at: "11:00")
    day.prompt("ses-a", at: "10:00", automation: true)
    day.prompt("ses-b", at: "10:30")
    day.seen("ses-child", parent: "ses-a", at: "10:15")
    day.prompt("ses-child", at: "10:20")
    let targets = day.targets()
    let expected: [Moment] = ["08:00", "10:00", "11:00"]
    #expect(targets.turnBoundaries(topLevelID: "ses-a") == expected.map(\.milliseconds))
    #expect(targets.turnBoundaries(topLevelID: "ses-child").isEmpty)
    #expect(targets.turnBoundaries(topLevelID: "ses-unknown").isEmpty)
  }

  @Test func theTimeBeforeTheFirstPromptIsTheOpeningTurnAlsoWhenThePromptIsTheFirstThingSeen() {
    var day = DayBuilder()
    day.prompt("ses-a", at: "10:00", automation: true)
    #expect(day.targets().turnBoundaries(topLevelID: "ses-a") == [Moment("10:00").milliseconds])
    #expect(!day.decision("ses-a", at: "09:59:59").automation)
    #expect(day.decision("ses-a", at: "10:00").automation)
  }

  @Test func ofTwoPromptsInOneMomentTheOneWithTheLaterIdentifierHasTheTurn() {
    for (owner, automation) in [("a", "b"), ("b", "a")] {
      var day = SampleRules.day()
      day.prompt("ses-a", at: "10:00", id: owner)
      day.prompt("ses-a", at: "10:00", automation: true, id: automation)
      #expect(day.decision("ses-a", at: "10:00").automation == (automation == "b"))
      #expect(day.targets().turnBoundaries(topLevelID: "ses-a").count == 2)
    }
  }

  @Test func onlyAnAutomationTurnIsMarkedAsOne() {
    var day = SampleRules.day()
    day.prompt("ses-a", at: "10:00", automation: true)
    day.prompt("ses-a", at: "11:00")
    #expect(!day.decision("ses-a", at: "09:00").automation)
    #expect(day.decision("ses-a", at: "10:00").automation)
    #expect(!day.decision("ses-a", at: "11:00").automation)
  }

  @Test func aSessionThatWasNeverSeenHasNoClient() {
    #expect(
      SampleRules.day().decision("ses-unknown", at: "10:00")
        == TargetDecision(target: .unassigned, automation: false, source: .none))
  }
}
