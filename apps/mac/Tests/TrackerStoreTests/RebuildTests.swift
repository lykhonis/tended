import Foundation
import Testing
import TrackerCore
import TrackerStore
import TrackerTestSupport

/// Nothing calculated is stored, so the audit tables alone give every result again.
@Suite struct RebuildTests {
  private static let auditTables = [
    "observation", "tracker_run", "import_range", "import_session", "config_version", "config_action", "correction",
    "report_snapshot",
  ]
  private static let days = [
    "across-midnight", "app-not-running", "currency-change", "cut-runs", "presence-example", "seven-projects",
    "shared-agent-time", "shared-repository-pinned", "shared-repository-session-range", "shared-repository-time-range",
    "three-lines",
  ]

  private struct Versions: Decodable {
    let versions: [ConfigVersion]
  }

  @Test(arguments: days)
  func theAuditTablesAloneGiveTheSameResult(name: String) throws {
    let fixture = try JSONDecoder().decode(
      CalculationInput.self, from: Data(contentsOf: Fixtures.url("days/\(name).json")))
    let versions = try JSONDecoder().decode(Versions.self, from: JSONEncoder().encode(fixture.config)).versions
    let day = StoredDay(
      observations: fixture.observations, appRuns: fixture.appRuns, imports: fixture.imports,
      corrections: fixture.corrections, versions: versions, now: fixture.now)

    let (original, copy) = (try TemporaryDatabase(), try TemporaryDatabase())
    let database = try original.open()
    try day.store(in: database)
    let stored = Calculation.run(
      try CalculationLoader(database: database).calculationInput(range: fixture.range, now: fixture.now, config: nil))
    #expect(stored == Calculation.run(fixture))
    #expect(!stored.lines.isEmpty)

    let snapshots = SnapshotStore(database: database)
    try snapshots.saveSnapshot(
      ReportSnapshot(
        id: "report-1", clientID: "client-a", startDay: "2026-01-01", endDay: "2026-01-31", lines: stored.lines,
        createdAt: 1))

    let rebuilt = try copy.open()
    let plain = try PlainConnection(path: copy.path)
    try plain.execute("ATTACH '\(original.path)' AS original")
    for table in Self.auditTables { try plain.execute("INSERT INTO main.\(table) SELECT * FROM original.\(table)") }
    try plain.execute("DETACH original")
    #expect(
      Calculation.run(
        try CalculationLoader(database: rebuilt).calculationInput(range: fixture.range, now: fixture.now, config: nil))
        == stored)
    let days = (start: "2026-01-01", end: "2026-01-31")
    let saved = try SnapshotStore(database: rebuilt).snapshots(clientID: "client-a", overlapping: days)
    #expect(saved.map(\.lines) == [stored.lines])
    #expect(try saved == snapshots.snapshots(clientID: "client-a", overlapping: days))
  }
}
