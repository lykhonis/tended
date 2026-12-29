import Testing
import TrackerCore

@Suite struct CorrectionTests {
  private func corrected(_ target: Target, _ id: String, created: Moment) -> TargetDecision {
    TargetDecision(
      target: target, automation: false, source: .correction(id: id, createdAt: created.milliseconds))
  }

  /// Prompts of the session of client A at 10:00, 11:00 and 12:00.
  private func day() -> DayBuilder {
    var day = SampleRules.day()
    for moment in ["10:00", "11:00", "12:00"] as [Moment] { day.prompt("ses-a", at: moment) }
    return day
  }

  @Test func aCorrectionRanksAboveAPin() {
    var day = SampleRules.day()
    day.pin("client-a", at: "09:00")
    day.prompt("ses-a", at: "10:00")
    day.correct("cor-1", to: "client-b", project: "app", session: "ses-a", created: "09:30")
    let target = Target.client(clientID: "client-b", projectID: "app")
    #expect(day.decision("ses-a", at: "10:00") == corrected(target, "cor-1", created: "09:30"))
  }

  @Test func aSessionCorrectionAppliesToEveryTurnOfThatSessionOnly() {
    var day = day()
    day.correct("cor-1", to: "client-b", session: "ses-a", created: "20:00")
    for moment in ["08:00", "10:00", "11:00", "12:00"] as [Moment] {
      #expect(day.target("ses-a", at: moment) == SampleRules.clientB)
    }
    day.correct("cor-2", to: nil, session: "ses-a", created: "21:00")
    for moment in ["08:00", "10:00", "11:00", "12:00"] as [Moment] {
      #expect(day.decision("ses-a", at: moment) == corrected(.ignored, "cor-2", created: "21:00"))
    }
    #expect(day.target("ses-b", at: "08:00") == SampleRules.clientB)
  }

  @Test(arguments: ["client-b", nil])
  func aSessionAndTimeCorrectionAppliesToTurnsThatStartInTheRange(clientID: String?) {
    var day = day()
    day.prompt("ses-b", at: "11:00")
    day.correct("cor-1", to: clientID, session: "ses-a", from: "11:00", until: "12:00", created: "20:00")
    let target = clientID == nil ? Target.ignored : SampleRules.clientB
    #expect(day.target("ses-a", at: "10:59:59") == SampleRules.clientA)
    #expect(day.target("ses-a", at: "11:00") == target)
    #expect(day.target("ses-a", at: "12:00") == SampleRules.clientA)
    #expect(day.target("ses-b", at: "11:00") == SampleRules.clientB)
  }

  @Test func aTimeCorrectionAssignsTheOwnerTurnsThatStartInTheRange() {
    var day = day()
    day.prompt("ses-a", at: "11:30", automation: true)
    day.correct("cor-1", to: "client-b", from: "07:00", until: "12:00", created: "20:00")
    #expect(day.target("ses-a", at: "08:00") == SampleRules.clientA)
    #expect(day.target("ses-a", at: "10:00") == SampleRules.clientB)
    #expect(day.target("ses-a", at: "11:29") == SampleRules.clientB)
    #expect(day.target("ses-a", at: "11:30") == SampleRules.clientA)
    #expect(day.target("ses-a", at: "12:00") == SampleRules.clientA)
  }

  @Test func aTimeExclusionAppliesToNoTurn() {
    var day = day()
    day.correct("cor-1", to: "client-b", from: "10:00", until: "12:00", created: "19:00")
    day.correct("cor-2", to: nil, from: "10:00", until: "12:00", created: "20:00")
    #expect(day.decision("ses-a", at: "10:00") == corrected(SampleRules.clientB, "cor-1", created: "19:00"))
  }

  @Test func aSessionCorrectionAlsoAppliesToAnAutomationTurn() {
    var day = SampleRules.day()
    day.prompt("ses-a", at: "10:00", automation: true)
    day.correct("cor-1", to: "client-b", session: "ses-a", created: "20:00")
    #expect(day.decision("ses-a", at: "10:00").automation)
    #expect(day.target("ses-a", at: "10:00") == SampleRules.clientB)
  }

  @Test func theCorrectionCreatedLastDecidesWhateverItsForm() {
    for (whole, ranged) in [("19:00", "20:00"), ("20:00", "19:00")] as [(Moment, Moment)] {
      let expected = whole.milliseconds < ranged.milliseconds ? SampleRules.clientB : SampleRules.website
      for session in ["ses-a", nil] {
        var day = day()
        day.correct("cor-w", to: "client-a", project: "website", session: "ses-a", created: whole)
        day.correct("cor-r", to: "client-b", session: session, from: "11:00", until: "12:00", created: ranged)
        #expect(day.target("ses-a", at: "11:00") == expected)
        #expect(day.target("ses-a", at: "10:00") == SampleRules.website)
        #expect(day.target("ses-a", at: "12:00") == SampleRules.website)
      }
    }
  }

  @Test func ofTwoCreatedInOneMomentTheOneWithTheLaterIdentifierDecides() {
    for session in ["ses-a", nil] {
      for (whole, ranged) in [("cor-1", "cor-2"), ("cor-2", "cor-1")] {
        var day = day()
        day.correct(whole, to: "client-a", project: "website", session: "ses-a", created: "20:00")
        day.correct(ranged, to: "client-b", session: session, from: "11:00", until: "12:00", created: "20:00")
        #expect(day.target("ses-a", at: "11:00") == (ranged == "cor-2" ? SampleRules.clientB : SampleRules.website))
      }
    }
  }

  @Test func aRevertedCorrectionDoesNothing() {
    var day = day()
    day.correct("cor-1", to: "client-b", session: "ses-a", created: "19:00")
    day.correct("cor-2", to: nil, session: "ses-a", created: "20:00", reverted: "21:00")
    #expect(day.decision("ses-a", at: "10:00") == corrected(SampleRules.clientB, "cor-1", created: "19:00"))
    day.correct("cor-3", to: nil, session: "ses-a", created: "20:30", reverted: "01-30 21:00")
    #expect(day.target("ses-a", at: "10:00") == SampleRules.clientB)
  }

  @Test func aCorrectionOnASubagentActsOnItsTopLevelSession() {
    var day = day()
    day.seen("ses-child", folder: "/work/a", parent: "ses-a", at: "10:10")
    day.seen("ses-grandchild", folder: "/work/a", parent: "ses-child", at: "10:20")
    day.correct("cor-1", to: "client-b", session: "ses-grandchild", from: "10:00", until: "10:30", created: "20:00")
    #expect(day.target("ses-a", at: "10:00") == SampleRules.clientB)
    #expect(day.target("ses-child", at: "10:10") == SampleRules.clientB)
    #expect(day.target("ses-a", at: "11:00") == SampleRules.clientA)
    day.correct("cor-2", to: nil, session: "ses-child", created: "21:00")
    #expect(day.target("ses-a", at: "11:00") == .ignored)
    #expect(day.target("ses-grandchild", at: "10:20") == .ignored)
  }

  /// The store refuses these; a rule that reads one must not give it a wider reach than it has.
  @Test func anIncompleteCorrectionDoesNothing() {
    var day = day()
    day.correct("cor-1", to: "client-b", session: "ses-a", from: "11:00", created: "20:00")
    day.correct("cor-2", to: "client-b", session: "ses-a", until: "11:00", created: "20:00")
    day.correct("cor-3", to: "client-b", created: "20:00")
    #expect(day.target("ses-a", at: "10:00") == SampleRules.clientA)
    #expect(day.target("ses-a", at: "11:00") == SampleRules.clientA)
    let withoutClient = Correction(
      id: "cor-4", kind: .assign, sessionID: "ses-a", startAt: nil, endAt: nil, clientID: nil, projectID: nil,
      createdAt: Moment("20:00").milliseconds, revertedAt: nil)
    let targets = Assignment.resolve(
      observations: day.observations, sessions: Facts.sessions(observations: day.observations), config: day.config,
      corrections: [withoutClient], coverage: [], zones: ZoneHistory(changes: []))
    #expect(targets.decision(sessionID: "ses-a", at: Moment("10:00").milliseconds).target == SampleRules.clientA)
  }
}
