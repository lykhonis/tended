import Testing
import TrackerCore

@Suite struct RunTargetTests {
  @Test func aRunAcrossTwoTurnsGivesAPieceForEach() {
    var day = SampleRules.day()
    day.prompt("ses-a", at: "10:00")
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    day.pin("client-b", at: "10:20", id: "pin")
    day.prompt("ses-a", at: "10:30")
    let runs = day.agentRuns()
    #expect(runs.map(\.range) == [stretch("10:00", "10:30"), stretch("10:30", "11:00")])
    #expect(runs.map(\.target) == [SampleRules.clientA, SampleRules.clientB])
    #expect(runs.map(\.evidence) == [["id-00003", "id-00004"], ["id-00003", "id-00004", "pin"]])
  }

  @Test func theEvidenceNamesTheCorrectionThatDecidedTheClient() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    day.correct("cor-1", to: "client-b", session: "ses-a", created: "20:00")
    #expect(day.agentRuns().map(\.target) == [SampleRules.clientB])
    #expect(day.agentRuns().map(\.evidence) == [["id-00002", "id-00003", "cor-1"]])
  }

  @Test func onlyTheRunsOfAnAutomationTurnAreMarked() {
    var day = SampleRules.day()
    day.prompt("ses-a", at: "10:00", automation: true)
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    day.prompt("ses-a", at: "10:30")
    #expect(day.agentRuns().map(\.automation) == [true, false])
  }

  @Test func aSubagentKeepsOneClientAcrossTheTurnsOfItsTopLevelSession() {
    var day = SampleRules.day()
    day.prompt("ses-a", at: "10:00")
    day.seen("ses-child", folder: "/work/b", parent: "ses-a", at: "10:10")
    day.agentRun("ses-child", from: "10:10", until: "11:00")
    day.pin("client-b", at: "10:20")
    day.prompt("ses-a", at: "10:30")
    let runs = day.agentRuns()
    #expect(runs.map(\.range) == [stretch("10:10", "10:30"), stretch("10:30", "11:00")])
    #expect(runs.map(\.target) == [SampleRules.clientA, SampleRules.clientA])
  }

  @Test func aRunWithoutAClientIsUnassigned() {
    var day = DayBuilder()
    day.agentRun("ses-x", from: "10:00", until: "11:00")
    #expect(day.agentRuns().map(\.target) == [.unassigned])
  }
}
