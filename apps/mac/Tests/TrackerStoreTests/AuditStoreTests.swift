import Foundation
import Testing
import TrackerCore
import TrackerStore

/// Corrections, imports and saved reports.
@Suite struct AuditStoreTests {
  private let file: TemporaryDatabase
  private let corrections: CorrectionStore
  private let imports: ImportStore
  private let snapshots: SnapshotStore
  private let plain: PlainConnection

  init() throws {
    file = try TemporaryDatabase()
    let database = try file.open()
    corrections = CorrectionStore(database: database)
    imports = ImportStore(database: database)
    snapshots = SnapshotStore(database: database)
    plain = try PlainConnection(path: file.path)
  }

  // MARK: Corrections

  @Test func correctionsComeBackFieldForFieldInTheOrderOfTheirCreation() throws {
    let added = [
      SampleCorrections.assign("cor-c", to: "client-a", project: "website", createdAt: 30),
      SampleCorrections.exclude("cor-b", createdAt: 20),
      SampleCorrections.assign("cor-a", to: "client-b", session: nil, createdAt: 30),
    ]
    for correction in added { try corrections.add(correction) }
    #expect(try corrections.corrections() == [added[1], added[2], added[0]])
  }

  @Test func aCorrectionIsRevertedOnceAndStays() throws {
    try corrections.add(SampleCorrections.assign("cor-a", to: "client-a"))
    try corrections.add(SampleCorrections.assign("cor-b", to: "client-a"))
    try corrections.revert(correctionID: "cor-a", at: 60)
    #expect(try corrections.corrections().map(\.revertedAt) == [60, nil])
    #expect(throws: CorrectionStoreError.alreadyReverted(id: "cor-a")) {
      try corrections.revert(correctionID: "cor-a", at: 70)
    }
    #expect(throws: CorrectionStoreError.unknownCorrection(id: "cor-c")) {
      try corrections.revert(correctionID: "cor-c", at: 70)
    }
    #expect(try corrections.corrections().map(\.revertedAt) == [60, nil])
  }

  @Test func aStoredCorrectionIsNotAddedAgain() throws {
    try corrections.add(SampleCorrections.assign("cor-a", to: "client-a"))
    #expect(throws: (any Error).self) { try corrections.add(SampleCorrections.assign("cor-a", to: "client-b")) }
    #expect(try corrections.corrections() == [SampleCorrections.assign("cor-a", to: "client-a")])
  }

  // MARK: Imports

  @Test func importsComeBackWithTheirSessions() throws {
    let first = ImportRecord(range: TimeRange(start: 10, end: 20), sessionIDs: ["ses_first", "ses_second"])
    let empty = ImportRecord(range: TimeRange(start: 20, end: 30), sessionIDs: [])
    // The same again, as after a second import of the same days.
    for (place, record) in [first, empty, first].enumerated() {
      try imports.recordImport(range: record.range, sessionIDs: record.sessionIDs, at: Int64(100 + place))
    }
    #expect(try imports.imports() == [first, empty, first])
    #expect(try plain.rows("SELECT created_at FROM import_range ORDER BY rowid") == [["100"], ["101"], ["102"]])
  }

  @Test func anImportIsStoredWithAllItsSessionsOrNotAtAll() throws {
    try plain.execute(
      """
      CREATE TRIGGER refuse BEFORE INSERT ON import_session WHEN NEW.session_id = 'ses_second'
      BEGIN SELECT RAISE(ABORT, 'refused by a test'); END
      """)
    #expect(throws: (any Error).self) {
      try imports.recordImport(
        range: TimeRange(start: 10, end: 20), sessionIDs: ["ses_first", "ses_second", "ses_third"], at: 100)
    }
    #expect(try plain.dump("import_range").isEmpty)
    #expect(try plain.dump("import_session").isEmpty)
  }

  // MARK: Saved reports

  private static func report(
    _ id: String = "report-1", client: String = "client-a", from start: LocalDay = "2026-01-01",
    to end: LocalDay = "2026-01-31", lines: [ReportLine] = [SampleReport.line(project: nil), SampleReport.line()],
    at moment: Int64 = 1000
  ) -> ReportSnapshot {
    ReportSnapshot(id: id, clientID: client, startDay: start, endDay: end, lines: lines, createdAt: moment)
  }

  private func savedInJanuary() throws -> [ReportSnapshot] {
    try snapshots.snapshots(clientID: "client-a", overlapping: (start: "2026-01-01", end: "2026-01-31"))
  }

  @Test func aSavedReportComesBackExactly() throws {
    try snapshots.saveSnapshot(Self.report())
    #expect(try savedInJanuary() == [Self.report()])
    let text = try #require(try plain.rows("SELECT lines FROM report_snapshot").first?.first ?? nil)
    #expect(text.contains(#""amount":98765432109876543.21,"#) && text.contains(#""perHour":49.4001}"#))
    #expect(text.contains(#""agentAmount":null,"#) && text.contains(#""hours":0.0833333333,"#))
  }

  @Test func theSameReportSavedAgainStoresNothing() throws {
    try snapshots.saveSnapshot(Self.report(at: 1000))
    let before = try plain.dump("report_snapshot")
    try snapshots.saveSnapshot(Self.report(at: 1000))
    try snapshots.saveSnapshot(Self.report(at: 2000))
    #expect(try plain.dump("report_snapshot") == before)
    #expect(try savedInJanuary() == [Self.report(at: 1000)])
  }

  @Test func linesStoredAsOtherTextWithTheSameValuesAreTheSame() throws {
    try plain.execute(
      "INSERT INTO report_snapshot VALUES ('report-1', 'client-a', '2026-01-01', '2026-01-31', '[ ]', 1000)")
    let before = try plain.dump("report_snapshot")
    try snapshots.saveSnapshot(Self.report(lines: []))
    #expect(try plain.dump("report_snapshot") == before)
  }

  @Test(arguments: [
    report(lines: [SampleReport.line(project: nil), SampleReport.line(hours: 1)]), report(client: "client-b"),
    report(from: "2026-01-02"), report(to: "2026-01-30"),
  ])
  func otherContentUnderAStoredIdentifierIsRefused(other: ReportSnapshot) throws {
    try snapshots.saveSnapshot(Self.report())
    let before = try plain.dump("report_snapshot")
    #expect(throws: SnapshotSaveError.otherContent(id: "report-1")) { try snapshots.saveSnapshot(other) }
    #expect(try plain.dump("report_snapshot") == before)
  }

  @Test func theSameContentUnderTwoIdentifiersIsTwoReports() throws {
    try snapshots.saveSnapshot(Self.report("report-1"))
    try snapshots.saveSnapshot(Self.report("report-2"))
    #expect(try savedInJanuary() == [Self.report("report-1"), Self.report("report-2")])
  }

  @Test func theSameReportSavedByManyAtOnceIsStoredOnce() async throws {
    let store = snapshots
    try await withThrowingTaskGroup { group in
      for _ in 0..<8 { group.addTask { try store.saveSnapshot(Self.report()) } }
      try await group.waitForAll()
    }
    #expect(try savedInJanuary() == [Self.report()])
  }

  @Test func aReportThatCouldNotBeReadAgainIsNotSaved() throws {
    #expect(throws: (any Error).self) {
      try snapshots.saveSnapshot(Self.report(lines: [SampleReport.line(hours: .nan)]))
    }
    #expect(try plain.dump("report_snapshot").isEmpty)
  }

  @Test(arguments: [("2026-02-30", "2026-03-01"), ("2026-01-01", "2026-1-31")])
  func aReportOfNoDayIsNotSaved(start: String, end: String) throws {
    #expect(throws: NoSuchDay.self) {
      try snapshots.saveSnapshot(Self.report(from: start, to: end))
    }
    #expect(try plain.dump("report_snapshot").isEmpty)
  }

  @Test(arguments: [
    ("2026-01-01", "2026-01-09", []), ("2026-01-01", "2026-01-10", ["10-20"]),
    ("2026-01-15", "2026-01-15", ["10-20"]), ("2026-01-20", "2026-01-21", ["10-20", "21-25"]),
    ("2026-01-22", "2026-01-31", ["21-25"]), ("2026-01-26", "2026-01-31", []),
    ("2025-01-01", "2027-01-01", ["10-20", "21-25"]),
  ])
  func savedReportsAreFoundByTheirDays(start: LocalDay, end: LocalDay, expected: [String]) throws {
    for report in [
      Self.report("report-1", from: "2026-01-10", to: "2026-01-20"),
      Self.report("report-2", from: "2026-01-21", to: "2026-01-25"), Self.report("report-3", client: "client-b"),
    ] { try snapshots.saveSnapshot(report) }
    let found = try snapshots.snapshots(clientID: "client-a", overlapping: (start: start, end: end))
    #expect(found.map { "\($0.startDay.suffix(2))-\($0.endDay.suffix(2))" } == expected)
  }
}
