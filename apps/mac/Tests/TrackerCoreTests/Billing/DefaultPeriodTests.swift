import Testing
import TrackerCore

@Suite struct DefaultPeriodTests {
  @Test(arguments: [
    ("2026-03-01", "2026-02-01", "2026-02-28"), ("2026-03-05", "2026-02-01", "2026-02-28"),
    ("2026-03-06", "2026-03-01", "2026-03-31"), ("2026-03-31", "2026-03-01", "2026-03-31"),
    ("2026-01-05", "2025-12-01", "2025-12-31"), ("2026-01-06", "2026-01-01", "2026-01-31"),
    ("2028-03-05", "2028-02-01", "2028-02-29"), ("2026-12-06", "2026-12-01", "2026-12-31"),
  ])
  func theFirstFiveDaysGiveTheMonthBefore(today: LocalDay, start: LocalDay, end: LocalDay) {
    let period = Billing.defaultPeriod(today: today)
    #expect(period.start == start)
    #expect(period.end == end)
  }
}
