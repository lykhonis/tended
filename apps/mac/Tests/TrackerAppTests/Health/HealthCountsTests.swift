import Foundation
import Testing
import TrackerCore

@testable import TrackerApp

@MainActor @Suite struct HealthCountsTests {
  @Test func whileNothingIsMissingThereIsNothingToShow() async {
    let bench = HealthBench()
    #expect(bench.model.missingEvents == nil)
    await bench.model.check()
    #expect(bench.model.missingEvents == nil)
  }

  @Test func missingEventsAreOneSentenceWithTheReasonsThatOccurred() async {
    let bench = HealthBench()
    bench.store.health.withLock { $0 = .success(.sample(issues: [.damaged: 1000], dropped: [.sizeLimit: 234])) }
    await bench.model.check()
    #expect(bench.model.missingEvents?.sentence == "1,234 events could not be recorded")
    #expect(bench.model.missingEvents?.reasons.map(\.count) == ["1,000", "234"])
  }

  @Test func oneMissingEventIsInTheSingular() async {
    let bench = HealthBench()
    bench.store.health.withLock { $0 = .success(.sample(issues: [.damaged: 1])) }
    await bench.model.check()
    #expect(bench.model.missingEvents?.sentence == "1 event could not be recorded")
  }

  @Test func everyReasonHasItsOwnWords() async {
    let bench = HealthBench(locale: Locale(identifier: "de_DE"))
    bench.store.health.withLock {
      $0 = .success(
        .sample(
          issues: Dictionary(uniqueKeysWithValues: IngestIssueReason.allCases.map { ($0, 1000) }),
          dropped: Dictionary(uniqueKeysWithValues: DropReason.allCases.map { ($0, 1000) })))
    }
    await bench.model.check()
    let count = IngestIssueReason.allCases.count + DropReason.allCases.count
    #expect(Set(bench.model.missingEvents?.reasons.map(\.label) ?? []).count == count)
    #expect(bench.model.missingEvents?.reasons.allSatisfy { $0.count == "1.000" } == true)
  }

  @Test(arguments: [
    ("en_US", "America/New_York", "Jan 15, 2026", "5:00"), ("de_DE", "Europe/Berlin", "15.01.2026", "11:00"),
    ("en_GB", "Asia/Tokyo", "15 Jan 2026", "19:00"),
  ])
  func theLastActivityIsInTheLocaleAndTimeZoneOfTheViewer(
    locale: String, zone: String, day: String, time: String
  ) async throws {
    let bench = HealthBench(locale: Locale(identifier: locale), timeZone: try #require(TimeZone(identifier: zone)))
    // 15 January 2026, 10:00 UTC.
    bench.store.health.withLock { $0 = .success(.sample(lastObservationAt: 1_768_471_200_000)) }
    await bench.model.check()
    let shown = try #require(bench.model.lastActivity)
    #expect(shown.hasPrefix("Last activity") && shown.contains(day) && shown.contains(time))
  }

  @Test func theActivityOfTodayIsNamedSo() async {
    let bench = HealthBench()
    bench.store.health.withLock { $0 = .success(.sample(lastObservationAt: bench.now.value)) }
    await bench.model.check()
    #expect(bench.model.lastActivity?.hasPrefix("Last activity today at") == true)
  }

  @Test func withoutAnObservationItSaysSo() async {
    let bench = HealthBench()
    await bench.model.check()
    #expect(bench.model.lastActivity == "No activity yet")
  }

  @Test func recordsThatCannotBeReadShowTheErrorAndClaimNothing() async {
    let bench = HealthBench()
    bench.store.health.withLock { $0 = .failure(SampleError("database is locked")) }
    await bench.model.check()
    #expect(bench.model.missingEvents == nil)
    #expect(bench.model.lastActivity == nil)
    #expect(bench.model.banners.count == 1)
    #expect(bench.model.banners.first?.explanation.technical == "database is locked")
    #expect(bench.model.status == .known(.recording))
    #expect(bench.model.menuBarIndicator == .recording)

    bench.store.health.withLock { $0 = .success(.sample()) }
    await bench.model.refresh()
    #expect(bench.model.banners.isEmpty)
  }
}
