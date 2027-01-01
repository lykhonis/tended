import Foundation
import Testing
import TrackerConfig
import TrackerCore

/// Moving the day from which the latest change applies.
@Suite struct StartDayTests {
  private static let first = handText(rate: "100")

  /// Version 1 has the rate 100 from 1 May, version 2 the rate 900 from today, and each note is one more version that
  /// changes only a comment.
  private func bench(notes: [String]) async throws -> (ServiceBench, ConfigService) {
    let bench = try ServiceBench([(sample(rate: 100), Self.first)], file: Self.first, kept: Self.first)
    let service = bench.service()
    for text in [handText(rate: "900")] + notes.map({ handText(rate: "900", note: $0) }) {
      bench.disk.save(text)
      try await service.look()
    }
    #expect(bench.store.versions.count == 2 + notes.count)
    bench.forgetWrites()
    return (bench, service)
  }

  private func history(_ bench: ServiceBench) throws -> ConfigHistory {
    try bench.store.connection(Power()).configHistory()
  }

  private func expectRates(_ expected: KeyValuePairs<LocalDay, Decimal>, _ history: ConfigHistory) {
    for (day, expected) in expected { #expect(rate(in: history, on: day) == expected, "\(day)") }
  }

  /// What the preview shows is what is in force afterwards.
  private func move(
    to day: LocalDay, _ expected: KeyValuePairs<LocalDay, Decimal>, _ bench: ServiceBench, _ service: ConfigService
  ) async throws {
    let preview = try history(bench).movingLatestChange(to: day)
    expectRates(expected, preview)
    #expect(try await service.applyFrom(version: 2, day: day) == .applied)
    expectRates(expected, try history(bench))
    #expect(try history(bench) == preview)
  }

  /// Moves version 2 back and then forward, past the day of every version after it.
  private func expectVersion2Moves(_ bench: ServiceBench, _ service: ConfigService) async throws {
    expectRates(["2026-05-01": 100, "2026-05-04": 100, today: 900], try history(bench))
    expectRates(["2026-05-01": 100, today: 100, "2026-06-01": 100], try history(bench).withoutLatestChange())
    try await move(
      to: "2026-05-03", ["2026-05-02": 100, "2026-05-03": 900, "2026-05-04": 900, today: 900], bench, service)
    #expect(await service.overview.notice?.appliesFrom == "2026-05-03")
    #expect(try bench.statusText("appliesFrom") == "2026-05-03")
    try await move(to: "2026-06-01", [today: 100, "2026-05-31": 100, "2026-06-01": 900], bench, service)
    #expect(
      bench.store.writes == [
        .action(version: 2, .applyFrom, day: "2026-05-03"), .action(version: 2, .applyFrom, day: "2026-06-01"),
      ])
  }

  private func expectRefused(_ versions: [Int], _ bench: ServiceBench, _ service: ConfigService) async throws {
    let before = await service.overview
    for version in versions {
      #expect(try await service.applyFrom(version: version, day: "2026-05-03") == .notLatest, "\(version)")
    }
    #expect(bench.store.writes.isEmpty)
    #expect(await service.overview == before)
  }

  @Test(arguments: [[], ["a comment"], ["a comment", "another one"]])
  func theLatestChangeMovesBelowVersionsOfCommentsAlone(notes: [String]) async throws {
    let (bench, service) = try await bench(notes: notes)
    try await expectRefused([-1, 0, 1] + (3..<5), bench, service)
    try await expectVersion2Moves(bench, service)
  }

  @Test func theLatestChangeMovesAfterAnUndoOfTheComment() async throws {
    let (bench, service) = try await bench(notes: ["a comment"])
    #expect(try await service.undo(version: 3, versionInForce: 3) == .undone(.holds(.version)))
    bench.forgetWrites()
    try await expectRefused([1, 3], bench, service)
    try await expectVersion2Moves(bench, service)
  }

  @Test func afterAnUndoOfTheChangeTheOneBeforeItMoves() async throws {
    let (bench, service) = try await bench(notes: [])
    #expect(try await service.undo(version: 2, versionInForce: 2) == .undone(.holds(.version)))
    #expect(try await service.applyFrom(version: 2, day: "2026-04-01") == .notLatest)
    #expect(try await service.applyFrom(version: 1, day: "2026-04-01") == .applied)
    expectRates(["2026-04-01": 100, today: 100], try history(bench))
  }

  @Test(arguments: [
    "", "today", "2026-02-30", "2027-02-29", "2026-13-01", "2026-1-05", "2026-05-3", "26-05-03", "12026-05-03",
    " 2026-05-03", "2026-05-03\n", "2026/05/03", "2026-05-03T00:00", "٢٠٢٦-٠٥-٠٣",
  ])
  func aTextThatIsNoDayStoresNothing(day: LocalDay) async throws {
    let (bench, service) = try await bench(notes: [])
    let before = await service.overview
    #expect(try await service.applyFrom(version: 2, day: day) == .noSuchDay)
    #expect(try await service.submit(sample(rate: 130), appliesFrom: day, versionInForce: 2) == .noSuchDay)
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.writes.isEmpty)
    #expect(await service.overview == before)
  }

  @Test func aLeapDayIsADay() async throws {
    let (_, service) = try await bench(notes: [])
    #expect(try await service.applyFrom(version: 2, day: "2028-02-29") == .applied)
    #expect(
      try await service.submit(sample(rate: 130), appliesFrom: "2028-02-29", versionInForce: 2) == .accepted(version: 3)
    )
  }

  @Test func aVersionThatChangedNothingHasNoDayToMove() async throws {
    let bench = try ServiceBench([(Config.empty, emptyText)], file: emptyText, kept: emptyText)
    try await expectRefused([0, 1, 2], bench, bench.service())
  }
}
