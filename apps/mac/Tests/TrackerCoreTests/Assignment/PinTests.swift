import Testing
import TrackerCore

@Suite struct PinTests {
  private func pinned(_ target: Target, _ id: String) -> TargetDecision {
    TargetDecision(target: target, automation: false, source: .pin(observationID: id))
  }

  /// Client B is pinned from 10:00.
  private func day() -> DayBuilder {
    var day = SampleRules.day()
    day.pin("client-b", at: "10:00", id: "pin-b")
    return day
  }

  @Test func aPinRanksAboveTheFolderRule() {
    var day = SampleRules.day()
    day.pin("client-b", project: "app", at: "10:00", id: "pin-b")
    day.prompt("ses-a", at: "09:59:59")
    day.prompt("ses-a", at: "10:00")
    #expect(day.target("ses-a", at: "09:59:59") == SampleRules.clientA)
    #expect(
      day.decision("ses-a", at: "10:00") == pinned(.client(clientID: "client-b", projectID: "app"), "pin-b"))
  }

  @Test func theOpeningTurnAndAnAutomationTurnTakeNoPin() {
    var day = day()
    day.seen("ses-new", folder: "/work/a", at: "10:30")
    day.prompt("ses-new", at: "11:00", automation: true)
    day.prompt("ses-new", at: "12:00")
    #expect(day.target("ses-new", at: "10:30") == SampleRules.clientA)
    #expect(day.target("ses-new", at: "11:00") == SampleRules.clientA)
    #expect(day.target("ses-new", at: "12:00") == SampleRules.clientB)
  }

  @Test(
    arguments: [
      (.pinEnded, .manual), (.screenLocked, .presence), (.systemSlept, .presence),
    ] as [(ObservationData, ObservationSource)])
  func aPinEndsAtUnpinLockAndSleep(data: ObservationData, source: ObservationSource) {
    var day = day()
    day.prompt("ses-a", at: "10:59:59")
    day.add(data, from: source, at: "11:00")
    day.prompt("ses-a", at: "11:00")
    day.add(.screenUnlocked, from: .presence, at: "11:30")
    day.add(.systemWoke, from: .presence, at: "11:30")
    day.prompt("ses-a", at: "12:00")
    #expect(day.target("ses-a", at: "10:59:59") == SampleRules.clientB)
    #expect(day.target("ses-a", at: "11:00") == SampleRules.clientA)
    #expect(day.target("ses-a", at: "12:00") == SampleRules.clientA)
  }

  @Test func nothingElseEndsAPin() {
    var day = day()
    day.prompt("ses-b", at: "10:10")
    day.add(.pauseStarted, from: .manual, at: "10:20")
    day.add(.pauseEnded, from: .manual, at: "10:30")
    day.add(.systemWoke, from: .presence, at: "10:40")
    day.add(.screenUnlocked, from: .presence, at: "10:40")
    day.prompt("ses-a", at: "01-06 11:00")
    #expect(day.target("ses-a", at: "01-06 11:00") == SampleRules.clientB)
  }

  @Test func theNextPinEndsAPin() {
    var day = day()
    day.pin("client-a", project: "website", at: "11:00", id: "pin-a")
    day.add(.pinEnded, from: .manual, at: "12:00")
    for moment in ["10:30", "11:00", "12:00"] as [Moment] { day.prompt("ses-b", at: moment) }
    #expect(day.decision("ses-b", at: "10:30") == pinned(SampleRules.clientB, "pin-b"))
    #expect(day.decision("ses-b", at: "11:00") == pinned(SampleRules.website, "pin-a"))
    #expect(day.decision("ses-b", at: "12:00").source == .folderRule(path: "/work/b"))
  }

  @Test func whatHappensInOneMomentCountsInTheOrderOfTheIdentifiers() {
    for (first, second) in [("a", "b"), ("b", "a")] {
      var pins = SampleRules.day()
      pins.pin("client-a", at: "10:00", id: first)
      pins.pin("client-b", at: "10:00", id: second)
      pins.prompt("ses-x", at: "10:30")
      #expect(pins.target("ses-x", at: "10:30") == (second == "b" ? SampleRules.clientB : SampleRules.clientA))
      var ended = SampleRules.day()
      ended.pin("client-b", at: "10:00", id: first)
      ended.add(.pinEnded, from: .manual, at: "10:00", id: second)
      ended.prompt("ses-a", at: "10:30")
      #expect(ended.target("ses-a", at: "10:30") == (second == "b" ? SampleRules.clientA : SampleRules.clientB))
    }
  }

  @Test func aPinEndsAtACleanStopAndIsNotOnAfterTheRestart() {
    for restart in ["11:00", "11:30"] as [Moment] {
      var day = day()
      day.appRuns = [DayBuilder.run(from: "09:00", stopped: "11:00"), DayBuilder.run(from: restart, stopped: "18:00")]
      for moment in ["10:59:59", "11:00", "12:00"] as [Moment] { day.prompt("ses-a", at: moment) }
      #expect(day.target("ses-a", at: "10:59:59") == SampleRules.clientB)
      #expect(day.target("ses-a", at: "11:00") == SampleRules.clientA)
      #expect(day.target("ses-a", at: "12:00") == SampleRules.clientA)
    }
  }

  @Test func aPinEndsAtTheLastSignOfLifeOfAnAppThatCrashed() {
    var day = day()
    day.appRuns = [DayBuilder.run(from: "09:00", alive: "11:00")]
    for moment in ["10:59:59", "11:00", "12:00"] as [Moment] { day.prompt("ses-a", at: moment) }
    #expect(day.target("ses-a", at: "10:59:59") == SampleRules.clientB)
    #expect(day.target("ses-a", at: "11:00") == SampleRules.clientA)
    day.appRuns.append(DayBuilder.run(from: "11:30", stopped: "18:00"))
    #expect(day.target("ses-a", at: "12:00") == SampleRules.clientA)
  }

  /// The last sign of life of the crashed app is still recent when the prompt is sent.
  @Test func aPinIsNotOnRightAfterACrashAndARestart() {
    var day = day()
    day.appRuns = [DayBuilder.run(from: "09:00", alive: "11:00"), DayBuilder.run(from: "11:01", alive: "11:01")]
    day.prompt("ses-a", at: "11:01:10")
    #expect(day.target("ses-a", at: "11:01:10", now: "11:01:20") == SampleRules.clientA)
  }

  @Test func aPinIsOnWhileTheAppIsStillRunning() {
    var day = day()
    day.appRuns = [DayBuilder.run(from: "09:00", alive: "11:00")]
    day.prompt("ses-a", at: "11:00:30")
    #expect(day.target("ses-a", at: "11:00:30", now: "11:00:40") == SampleRules.clientB)
  }

  @Test func aPinOutsideTheRunningTimesIsNeverOn() {
    var day = day()
    day.appRuns = [DayBuilder.run(from: "10:01", stopped: "18:00")]
    day.prompt("ses-a", at: "10:30")
    #expect(day.target("ses-a", at: "10:30") == SampleRules.clientA)
  }

  @Test func ofTwoRunningTimesThatOverlapTheOneThatEndsFirstEndsThePin() {
    for runs in [["11:00", "18:00"], ["18:00", "11:00"]] as [[Moment]] {
      var day = day()
      day.appRuns = runs.map { DayBuilder.run(from: "09:00", stopped: $0) }
      day.prompt("ses-a", at: "10:30")
      day.prompt("ses-a", at: "11:30")
      #expect(day.target("ses-a", at: "10:30") == SampleRules.clientB)
      #expect(day.target("ses-a", at: "11:30") == SampleRules.clientA)
    }
  }

  /// One repository serves both clients: its folder rule names client A.
  @Test func inASharedRepositoryATurnStaysWithThePinnedClient() {
    var day = SampleRules.day()
    day.prompt("ses-a", at: "09:00")
    day.pin("client-b", at: "10:00", id: "pin-b")
    day.prompt("ses-a", at: "10:15")
    day.add(.pinEnded, from: .manual, at: "10:30")
    day.prompt("ses-a", at: "13:00")
    #expect(day.target("ses-a", at: "10:10") == SampleRules.clientA)
    #expect(day.decision("ses-a", at: "10:15") == pinned(SampleRules.clientB, "pin-b"))
    #expect(day.decision("ses-a", at: "12:59:59") == pinned(SampleRules.clientB, "pin-b"))
    #expect(day.target("ses-a", at: "13:00") == SampleRules.clientA)
  }
}
