import Testing
import TrackerCore

@Suite struct SnapshotDaysTests {
  private func snapshot(_ start: LocalDay, _ end: LocalDay) -> ReportSnapshot {
    ReportSnapshot(id: "snap-1", clientID: "client-a", startDay: start, endDay: end, lines: [], createdAt: 1)
  }

  @Test func theFirstLastAndAMiddleDayAreCovered() {
    let report = snapshot("2026-01-05", "2026-01-09")
    #expect(report.covers("2026-01-05"))
    #expect(report.covers("2026-01-07"))
    #expect(report.covers("2026-01-09"))
  }

  @Test func theDayBeforeAndTheDayAfterAreNotCovered() {
    let report = snapshot("2026-01-05", "2026-01-09")
    #expect(!report.covers("2026-01-04"))
    #expect(!report.covers("2026-01-10"))
  }

  @Test func aSnapshotOfOneDayCoversThatDay() {
    let report = snapshot("2026-01-05", "2026-01-05")
    #expect(report.covers("2026-01-05"))
    #expect(!report.covers("2026-01-04"))
    #expect(!report.covers("2026-01-06"))
  }
}
