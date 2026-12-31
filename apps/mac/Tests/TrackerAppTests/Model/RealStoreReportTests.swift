import Testing
import TrackerCore
import TrackerReport
import TrackerStore

@testable import TrackerApp

@MainActor @Suite struct RealStoreReportTests {
  @Test func aSavedReportIsComparedWithTheOneAfterACorrection() async throws {
    try await withTemporaryFolder { folder in
      let database = try TrackerDatabase(path: "\(folder)/tracker.sqlite")
      try InventedDay.ofWork().store(in: database)
      let calculation = CalculationLoader(database: database)
      let reports = ReportService(calculation: calculation, snapshots: SnapshotStore(database: database))
      let now = InventedDay.at("12:00")
      func lines() throws -> [ReportLine] {
        Calculation.run(try calculation.calculationInput(range: InventedDay.range, now: now, config: nil)).lines
          .filter { $0.clientID == "client-a" }
      }
      func report() throws -> ClientReport {
        try reports.report(clientID: "client-a", startDay: InventedDay.day, endDay: InventedDay.day, now: now)
      }

      let before = try report()
      let savedLines = try lines()
      #expect(before.content.lines == savedLines && !savedLines.isEmpty)
      try reports.save(before, id: "report-1", at: now)
      #expect(try reports.comparisons(with: before).map(\.differences) == [[]])

      let actions = Actions(
        corrections: CorrectionStore(database: database), observations: ObservationStore(database: database),
        now: { now })
      try await actions.store(actions.assignment(of: .session("ses-agent"), to: "client-b"))
      let after = try report()
      #expect(after != before)
      let comparisons = try reports.comparisons(with: after)
      #expect(comparisons.count == 1 && comparisons.first?.snapshot.id == "report-1")
      #expect(comparisons.first?.snapshot.lines == savedLines)
      let differences = Billing.differences(before: savedLines, after: try lines())
      #expect(comparisons.first?.differences == differences && differences.count == 1)
    }
  }
}
