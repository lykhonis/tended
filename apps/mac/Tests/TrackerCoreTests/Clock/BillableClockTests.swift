import Foundation
import Testing
import TrackerCore

@Suite struct BillableClockTests {
  private let clientA = SampleClock.on("client-a")
  private let clientB = SampleClock.on("client-b")

  private func rows(
    _ attention: [AttentionSegment], _ runs: [AgentRun] = [], _ clients: [ConfigClient] = []
  ) -> [ClockRow] {
    SampleClock.build(attention, runs, clients).map(ClockRow.init)
  }

  @Test func attentionWinsOverWaitingAndWaitingOverAgentTime() {
    let rows = rows(
      [SampleClock.attended("10:00", "10:10"), SampleClock.attended("10:10", "10:20", kind: .attendedWait)],
      [SampleClock.ran("10:05", "10:30")])
    #expect(
      rows == [
        ClockRow("10:00", "10:10", .attention), ClockRow("10:10", "10:20", .attendedWait),
        ClockRow("10:20", "10:30", .agent),
      ])
  }

  /// The order holds also for input in which the kinds overlap.
  @Test func ofOverlappingKindsTheFirstInTheOrderCounts() {
    let rows = rows(
      [SampleClock.attended("10:00", "10:20", kind: .attendedWait), SampleClock.attended("10:05", "10:10")],
      [SampleClock.ran("10:00", "10:30")])
    #expect(
      rows == [
        ClockRow("10:00", "10:05", .attendedWait), ClockRow("10:05", "10:10", .attention),
        ClockRow("10:10", "10:20", .attendedWait), ClockRow("10:20", "10:30", .agent),
      ])
  }

  @Test func theClocksOfTwoClientsOverlap() {
    let rows = rows(
      [SampleClock.attended("10:00", "10:20", clientB)],
      [SampleClock.ran("10:00", "10:30", clientA), SampleClock.ran("10:10", "10:30", clientB, session: "ses-b")])
    #expect(
      rows == [
        ClockRow("10:00", "10:30", .agent, "client-a"), ClockRow("10:00", "10:20", .attention, "client-b"),
        ClockRow("10:20", "10:30", .agent, "client-b"),
      ])
  }

  @Test func agentTimeThatIsNotBilledIsOffTheClock() {
    let rows = rows(
      [SampleClock.attended("10:00", "10:10")], [SampleClock.ran("10:05", "10:30")],
      [client("client-a", terms(agentBilled: false))])
    #expect(rows == [ClockRow("10:00", "10:10", .attention)])
  }

  @Test func aWaitThatIsNotBilledIsNoAttention() {
    let rows = rows(
      [SampleClock.attended("10:00", "10:20", kind: .attendedWait)], [SampleClock.ran("10:05", "10:30")],
      [client("client-a", terms(attendedWaitBilled: false))])
    #expect(rows == [ClockRow("10:05", "10:30", .agent)])
  }

  @Test func neitherIsOnTheClockWhenNeitherIsBilled() {
    let rows = rows(
      [SampleClock.attended("10:00", "10:20", kind: .attendedWait)], [SampleClock.ran("10:05", "10:30")],
      [client("client-a", terms(agentBilled: false, attendedWaitBilled: false))])
    #expect(rows.isEmpty)
  }

  @Test func aRunOfAnAutomationIsNeverOnTheClock() {
    let rows = rows(
      [], [SampleClock.ran("10:00", "10:30", automation: true), SampleClock.ran("10:10", "10:20", session: "ses-b")])
    #expect(rows == [ClockRow("10:10", "10:20", .agent)])
  }

  @Test func onlyTimeWithAClientIsOnAClock() {
    let rows = rows(
      [
        SampleClock.attended("10:00", "10:10", .unassigned), SampleClock.attended("10:10", "10:20", .ignored),
        SampleClock.attended("10:20", "10:30", .unassigned, kind: .elsewhere, session: nil),
      ],
      [SampleClock.ran("10:00", "10:30", .unassigned), SampleClock.ran("10:00", "10:30", .ignored, session: "ses-b")])
    #expect(rows.isEmpty)
  }

  @Test func agentTimeOfSeveralProjectsIsSharedBetweenTheProjectsAndNotTheRuns() throws {
    let segments = SampleClock.build(
      [],
      [
        SampleClock.ran("10:00", "10:30", SampleClock.on("client-a", "website"), session: "ses-a"),
        SampleClock.ran("10:10", "10:20", SampleClock.on("client-a", "website"), session: "ses-b"),
        SampleClock.ran("10:10", "10:30", SampleClock.on("client-a", "app"), session: "ses-c"),
      ])
    #expect(
      segments.map(ClockRow.init) == [
        ClockRow("10:00", "10:10", .agent, projects: ["website"]),
        ClockRow("10:10", "10:20", .agent, projects: ["app", "website"]),
        ClockRow("10:20", "10:30", .agent, projects: ["app", "website"]),
      ])
    let half = try #require(Decimal(string: "0.5"))
    #expect(segments[1].projectShares.map(\.share) == [half, half])
  }

  @Test func whileTheOwnerAttendsAProjectNothingGoesToTheOthers() {
    let rows = rows(
      [SampleClock.attended("10:00", "10:10", SampleClock.on("client-a", "website"))],
      [SampleClock.ran("10:00", "10:20", SampleClock.on("client-a", "app"))])
    #expect(
      rows == [
        ClockRow("10:00", "10:10", .attention, projects: ["website"]),
        ClockRow("10:10", "10:20", .agent, projects: ["app"]),
      ])
  }

  @Test(arguments: 1...20)
  func theSharesSumToOne(count: Int) throws {
    let runs = (1...count).map { number in
      SampleClock.ran("10:00", "10:30", SampleClock.on("client-a", "project-\(number)"), session: "ses-\(number)")
    }
    let segments = SampleClock.build([], runs)
    try #require(segments.count == 1)
    #expect(segments[0].projectShares.count == count)
    #expect(segments[0].projectShares.reduce(0) { $0 + $1.share } == 1)
  }

  /// 23:50 to 00:10 lies in two days, and agent time is billed on the second only.
  @Test func agentTimeIsCutAtMidnightAndTheTermsOfEachDayApply() {
    let config = ConfigHistory(versions: [
      version(1, document([client("client-a", terms(agentBilled: false))]), from: "2026-01-01"),
      version(2, document([client("client-a")]), from: "2026-01-06"),
    ])
    let runs = [SampleClock.ran("23:50", "01-06 00:10")]
    let segments = BillableClock.build(
      attention: [], agentRuns: runs, settings: config.settings, terms: config.terms, zones: ZoneHistory(changes: []))
    #expect(segments.map(ClockRow.init) == [ClockRow("01-06 00:00", "01-06 00:10", .agent)])
    let billed = SampleClock.build([], runs)
    #expect(
      billed.map(ClockRow.init) == [
        ClockRow("23:50", "01-06 00:00", .agent), ClockRow("01-06 00:00", "01-06 00:10", .agent),
      ])
  }

  /// In Tokyo, 9 hours ahead, 15:00 is midnight.
  @Test func midnightIsThatOfTheTimeZone() {
    let zones = ZoneHistory(changes: [ZoneChange(at: 0, identifier: "Asia/Tokyo")])
    let segments = SampleClock.build([], [SampleClock.ran("14:50", "15:10")], zones: zones)
    #expect(
      segments.map(ClockRow.init) == [ClockRow("14:50", "15:00", .agent), ClockRow("15:00", "15:10", .agent)])
  }

  @Test func aSegmentNamesItsFactsAndNoSession() {
    let segments = SampleClock.build(
      [SampleClock.attended("10:00", "10:10", session: "ses-x", evidence: ["input-2", "view-1"])],
      [
        SampleClock.ran("10:10", "10:20", session: "ses-b", evidence: ["b-start", "b-end", "pin-1"]),
        SampleClock.ran("10:05", "10:20", session: "ses-a", evidence: ["a-start", "a-end", "pin-1"]),
      ])
    #expect(
      segments.map(\.evidence) == [
        ["input-2", "view-1"], ["a-start", "a-end", "pin-1", "b-start", "b-end"],
      ])
  }

  @Test func attentionWithoutASessionNamesNone() {
    let segments = SampleClock.build([SampleClock.attended("10:00", "10:10", session: nil, evidence: ["pin-1"])], [])
    #expect(segments.map(\.evidence) == [["pin-1"]])
    #expect(segments.flatMap(\.projectShares).map(\.sessionIDs) == [[]])
  }

  @Test func theShareOfAProjectNamesTheSessionsOfThatProject() {
    let website = SampleClock.on("client-a", "website")
    let segments = SampleClock.build(
      [SampleClock.attended("10:00", "10:10", website, session: "ses-x")],
      [
        SampleClock.ran("10:10", "10:20", website, session: "ses-c"),
        SampleClock.ran("10:10", "10:20", SampleClock.on("client-a", "app"), session: "ses-b"),
        SampleClock.ran("10:00", "10:20", website, session: "ses-a"),
      ])
    #expect(segments.map { $0.projectShares.map(\.projectID) } == [["website"], ["app", "website"]])
    #expect(segments.map { $0.projectShares.map(\.sessionIDs) } == [[["ses-x"]], [["ses-b"], ["ses-a", "ses-c"]]])
  }

  /// The same facts can stand behind two sessions.
  @Test func anotherSessionIsAnotherSegment() {
    let segments = SampleClock.build(
      [
        SampleClock.attended("10:00", "10:10", session: "ses-a"),
        SampleClock.attended("10:10", "10:20", session: "ses-b"),
      ], [])
    #expect(segments.flatMap(\.projectShares).map(\.sessionIDs) == [["ses-a"], ["ses-b"]])
  }

  /// The edges of a run under attention do not cut the attention.
  @Test func stretchesThatSayTheSameAreOneSegment() {
    let segments = SampleClock.build(
      [SampleClock.attended("10:00", "10:30", basis: .estimated)],
      [SampleClock.ran("10:05", "10:10"), SampleClock.ran("10:20", "10:25")])
    #expect(segments.map(ClockRow.init) == [ClockRow("10:00", "10:30", .attention)])
    #expect(segments.map(\.basis) == [.estimated])
  }
}
