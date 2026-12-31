import Foundation
import Testing
import TrackerCore
import TrackerReport

@Suite struct ReportServiceTests {
  private let snapshots = MemorySnapshots()

  private func report(_ day: String, _ client: String, _ start: LocalDay, _ end: LocalDay) throws -> ClientReport {
    let calculation = try MemoryCalculation(day: day)
    return try ReportService(calculation: calculation, snapshots: snapshots)
      .report(clientID: client, startDay: start, endDay: end, now: calculation.now)
  }

  private func service() throws -> ReportService {
    ReportService(calculation: try MemoryCalculation(day: "presence-example"), snapshots: snapshots)
  }

  private func clientReport(from start: LocalDay, to end: LocalDay, _ lines: [ReportLine]) -> ClientReport {
    ClientReport(clientID: "client-a", content: SampleReport.report(from: start, to: end, lines))
  }

  @Test func aReportHoldsWhatWasCalculatedForItsClientOnly() throws {
    let made = try report("shared-agent-time", "client-a", "2026-01-05", "2026-01-05")
    let input = try MemoryCalculation(day: "shared-agent-time")
    let result = Calculation.run(input.calculationInput(range: input.fixtureRange, now: input.now, config: nil))
    let lines = result.lines.filter { $0.clientID == "client-a" }
    #expect(lines.count == 3)
    #expect(made.clientID == "client-a")
    #expect(
      made.content
        == ReportInput(
          clientName: "Client A", startDay: "2026-01-05", endDay: "2026-01-05", lines: lines,
          total: Billing.totals(lines: lines).first, unassigned: UnassignedTime.total(result.unassigned),
          withheldTitles: [],
          projectNames: ["app": "App", "website": "Website"]))
  }

  /// The day is one of Berlin, so it starts and ends at 23:00 in UTC.
  @Test func thePeriodIsOfLocalDays() throws {
    let calculation = try MemoryCalculation(day: "across-midnight")
    let made = try ReportService(calculation: calculation, snapshots: snapshots)
      .report(clientID: "client-a", startDay: "2026-01-06", endDay: "2026-01-06", now: calculation.now)
    #expect(calculation.ranges.last == calculation.fixtureRange)
    #expect(made.content.lines.map(\.day) == ["2026-01-06", "2026-01-06"])
  }

  /// On 6 January at 00:30 in Berlin the owner is in New York again, where it is 18:30 on the 5th. Between the two
  /// parts of the 6th lies the evening of the 5th, which is not in the period. A run without a client goes from 23:50 to
  /// 01:20 in Berlin: 10 min on the 5th, 30 on the 6th, and 50 on the 5th again.
  @Test func aDayOutsideThePeriodHasNoLineAndNoUnassignedTime() throws {
    let midnight: Int64 = 1_767_654_000_000
    let minute: Int64 = 60_000
    let fixture = try MemoryCalculation(day: "across-midnight")
      .calculationInput(range: TimeRange(start: 0, end: 1), now: midnight + 1440 * minute, config: nil)
    let zones = [(-1440, "Europe/Berlin"), (30, "America/New_York")].map { offset, identifier in
      Observation(
        id: "zone\(offset)", source: .presence, at: midnight + Int64(offset) * minute, sessionID: nil,
        data: .timezoneChanged(identifier: identifier))
    }
    let run = [(-10, ObservationData.runStarted), (80, .runEnded(outcome: .succeeded))].map { offset, data in
      Observation(
        id: "run\(offset)", source: .server, at: midnight + Int64(offset) * minute, sessionID: "ses-nobody", data: data)
    }
    let facts = fixture.observations.filter { $0.data.kind != .timezoneChanged } + zones + run
    let calculation = MemoryCalculation(
      CalculationInput(
        observations: facts, imports: fixture.imports, appRuns: fixture.appRuns, corrections: fixture.corrections,
        config: fixture.config, range: fixture.range, now: fixture.now))
    let service = ReportService(calculation: calculation, snapshots: snapshots)
    let fifth = try service.report(clientID: "client-a", startDay: "2026-01-05", endDay: "2026-01-05", now: fixture.now)
    let sixth = try service.report(clientID: "client-a", startDay: "2026-01-06", endDay: "2026-01-06", now: fixture.now)
    #expect(Set(fifth.content.lines.map(\.day)) == ["2026-01-05"])
    #expect(Set(sixth.content.lines.map(\.day)) == ["2026-01-06"])
    #expect(fifth.content.unassigned == UnassignedTime(attentionSeconds: 0, agentSeconds: 60 * 60))
    #expect(sixth.content.unassigned == UnassignedTime(attentionSeconds: 0, agentSeconds: 30 * 60))
  }

  @Test func aPeriodWithoutTimeHasNoTotal() throws {
    let made = try report("presence-example", "client-a", "2026-02-01", "2026-02-28")
    #expect(made.content.lines.isEmpty)
    #expect(made.content.total == nil)
  }

  @Test(arguments: [
    ("2026-01-06", "2026-01-05"), ("2026-02-30", "2026-03-01"), ("2026-01-05", "2026-02-30"), ("", "2026-01-05"),
  ])
  func aPeriodThatDoesNotExistIsRefused(start: LocalDay, end: LocalDay) throws {
    #expect(throws: ReportError.noSuchPeriod(startDay: start, endDay: end)) {
      try report("presence-example", "client-a", start, end)
    }
  }

  @Test func aClientThatDoesNotExistIsRefused() throws {
    #expect(throws: ReportError.unknownClient(id: "client-x")) {
      try report("presence-example", "client-x", "2026-01-05", "2026-01-05")
    }
  }

  /// The reports of clients A, B and C. Each title is of a session in client A's folder: from 09:00 it works for client B,
  /// who is pinned until 09:30, and from 13:00 for client A.
  private func reports(ofSharedSessions titles: [String?]) throws -> [ClientReport] {
    let minute: Int64 = 60_000
    let nine: Int64 = 1_767_603_600_000
    let fact = { (id: String, source: ObservationSource, after: Int, session: String?, data: ObservationData) in
      Observation(id: id, source: source, at: nine + Int64(after) * minute, sessionID: session, data: data)
    }
    let sessions = titles.enumerated().flatMap { number, title -> [Observation] in
      let session = "ses-\(number)"
      let seen = SessionFacts(directory: "/work/a", title: title)
      return [fact("\(session)-seen", .server, number - 30, session, .sessionSeen(seen))]
        + [number, 240 + number].flatMap { start in
          [
            fact("\(session)-\(start)-1", .server, start, session, .promptSent(messageID: "msg", automation: false)),
            fact("\(session)-\(start)-2", .server, start, session, .runStarted),
            fact("\(session)-\(start)-3", .server, start + 60, session, .runEnded(outcome: .succeeded)),
          ]
        }
    }
    let pin = [
      fact("pin-1", .manual, 0, nil, .pinStarted(clientID: "client-b", projectID: nil)),
      fact("unpin-1", .manual, 30, nil, .pinEnded),
    ]
    let clientIDs = ["client-a", "client-b", "client-c"]
    let clients = clientIDs.map { id in
      ConfigClient(
        id: id, name: id, archived: false, terms: .defaults, projects: [],
        folders: id == "client-a" ? [ConfigFolder(path: "/work/a", projectID: nil)] : [], sites: [], apps: [])
    }
    let version = ConfigVersion(
      version: 1,
      document: ConfigDocument(
        settings: .defaults, clients: clients, ignoredFolders: [], sharedFolders: [],
        ignoredSites: [], ignoredApps: [], capture: .defaults),
      origin: .file,
      acceptedAt: 1, appliesFrom: "2026-01-01", undone: false)
    let now = nine + 600 * minute
    let calculation = MemoryCalculation(
      CalculationInput(
        observations: sessions + pin, imports: [],
        appRuns: [AppRun(startedAt: nine - 60 * minute, lastAliveAt: now, stoppedAt: now)], corrections: [],
        config: ConfigHistory(versions: [version]), range: TimeRange(start: nine, end: now), now: now))
    let service = ReportService(calculation: calculation, snapshots: snapshots)
    return try clientIDs.map {
      try service.report(clientID: $0, startDay: "2026-01-05", endDay: "2026-01-05", now: now)
    }
  }

  @Test func theTitlesOfSharedSessionsAreLeftOutAndNamedToTheOwner() throws {
    let reports = try reports(ofSharedSessions: ["Price list", "Login"])
    #expect(reports.map(\.content.withheldTitles) == [["Price list", "Login"], ["Price list", "Login"], []])
    #expect(reports.map(\.content.lines.count) == [1, 1, 0])
    for line in reports.flatMap(\.content.lines) {
      #expect(line.sessionTitles.isEmpty)
      #expect(line.segments.contains { !$0.projectShares.flatMap(\.sessionIDs).isEmpty })
    }
  }

  @Test(arguments: [(["Login", "Login"], ["Login"]), ([nil, "Login"], ["Login"]), ([nil], [])])
  func aWithheldTitleIsNamedOnceAndOnlyWhenThereIsOne(titles: [String?], expected: [String]) throws {
    #expect(try reports(ofSharedSessions: titles).map(\.content.withheldTitles) == [expected, expected, []])
  }

  @Test func aSavedReportHoldsNoWithheldTitle() throws {
    let made = try #require(try reports(ofSharedSessions: ["Price list"]).first)
    try service().save(made, id: "report-1", at: 1)
    #expect(snapshots.all.map(\.lines) == [made.content.lines])
    #expect(snapshots.all.flatMap(\.lines).flatMap(\.sessionTitles).isEmpty)
  }

  @Test func savingKeepsTheLinesAsTheyAre() throws {
    let made = try report("shared-repository-pinned", "client-b", "2026-01-05", "2026-01-05")
    try service().save(made, id: "report-1", at: 1_767_700_000_000)
    #expect(
      snapshots.all == [
        ReportSnapshot(
          id: "report-1", clientID: "client-b", startDay: "2026-01-05", endDay: "2026-01-05",
          lines: made.content.lines, createdAt: 1_767_700_000_000)
      ])
    let line = try #require(snapshots.all.first?.lines.first)
    #expect(line.rows.count == 2)
    #expect(!line.segments.isEmpty)
  }

  @Test func aReportThatWasNotSavedIsAnError() throws {
    let service = ReportService(
      calculation: try MemoryCalculation(day: "presence-example"), snapshots: MemorySnapshots(isFull: true))
    #expect(throws: MemorySnapshots.Full.self) {
      try service.save(clientReport(from: "2026-01-05", to: "2026-01-05", []), id: "report-1", at: 1)
    }
  }

  @Test func aReportSavedTwiceUnderOneIdentifierIsComparedOnce() throws {
    let made = try report("shared-repository-pinned", "client-b", "2026-01-05", "2026-01-05")
    let service = try service()
    try service.save(made, id: "report-1", at: 1)
    try service.save(made, id: "report-1", at: 2)
    #expect(snapshots.all.map(\.createdAt) == [1])
    #expect(try service.comparisons(with: made).map(\.snapshot.id) == ["report-1"])
  }

  @Test func aReportSavedUnderTwoIdentifiersIsTwoSavedReports() throws {
    let made = try report("shared-repository-pinned", "client-b", "2026-01-05", "2026-01-05")
    let service = try service()
    try service.save(made, id: "report-1", at: 1)
    try service.save(made, id: "report-2", at: 2)
    #expect(snapshots.all.map(\.id) == ["report-1", "report-2"])
    #expect(try service.comparisons(with: made).map(\.snapshot.id) == ["report-1", "report-2"])
  }

  @Test func otherContentUnderASavedIdentifierIsAnError() throws {
    let service = try service()
    try service.save(clientReport(from: "2026-01-05", to: "2026-01-05", []), id: "report-1", at: 1)
    let saved = snapshots.all
    #expect(throws: SnapshotSaveError.otherContent(id: "report-1")) {
      try service.save(clientReport(from: "2026-01-05", to: "2026-01-06", []), id: "report-1", at: 2)
    }
    #expect(snapshots.all == saved)
  }

  @Test func theSameReportAgainHasNoDifference() throws {
    let made = try report("shared-repository-pinned", "client-b", "2026-01-05", "2026-01-05")
    try service().save(made, id: "report-1", at: 1)
    let comparisons = try service().comparisons(with: made)
    #expect(comparisons.map(\.snapshot) == snapshots.all)
    #expect(comparisons.map(\.differences) == [[]])
  }

  @Test func aLaterReportListsExactlyTheLinesThatDiffer() throws {
    let line = { (day: LocalDay, project: String?, hours: String) in
      SampleReport.line(on: day, project: project, [row(.attention, hours)])
    }
    let before = [
      line("2026-01-05", nil, "1"), line("2026-01-06", nil, "2"), line("2026-01-07", nil, "3"),
      line("2026-01-08", "app", "4"),
    ]
    let after = [
      line("2026-01-06", nil, "2"), line("2026-01-07", nil, "3.25"), line("2026-01-08", "website", "4"),
      line("2026-01-09", nil, "5"),
    ]
    try service().save(clientReport(from: "2026-01-05", to: "2026-01-08", before), id: "report-1", at: 1)
    let comparisons = try service().comparisons(with: clientReport(from: "2026-01-06", to: "2026-01-09", after))
    #expect(
      comparisons.map(\.differences) == [
        [
          LineDifference(day: "2026-01-07", clientID: "client-a", projectID: nil, before: before[2], after: after[1]),
          LineDifference(day: "2026-01-08", clientID: "client-a", projectID: "app", before: before[3], after: nil),
          LineDifference(day: "2026-01-08", clientID: "client-a", projectID: "website", before: nil, after: after[2]),
        ]
      ])
  }

  @Test func eachSavedReportWithACommonDayIsCompared() throws {
    let line = { (hours: String) in SampleReport.line(on: "2026-01-05", [row(.attention, hours)]) }
    let service = try service()
    try service.save(clientReport(from: "2026-01-01", to: "2026-01-04", []), id: "report-1", at: 1)
    try service.save(clientReport(from: "2026-01-01", to: "2026-01-31", [line("1")]), id: "report-2", at: 2)
    try service.save(clientReport(from: "2026-01-05", to: "2026-01-05", [line("2")]), id: "report-3", at: 3)
    try service.save(
      ClientReport(clientID: "client-b", content: SampleReport.report([line("9")])), id: "report-4", at: 4)
    let comparisons = try service.comparisons(with: clientReport(from: "2026-01-05", to: "2026-01-05", [line("2")]))
    #expect(comparisons.map(\.snapshot.createdAt) == [2, 3])
    #expect(comparisons.map(\.differences.count) == [1, 0])
  }
}
