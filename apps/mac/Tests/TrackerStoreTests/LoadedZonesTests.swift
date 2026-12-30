import Testing
import TrackerCore
import TrackerStore

@Suite struct LoadedZonesTests {
  private static let day: Int64 = 86_400_000
  private static let noonOn6January: Int64 = 1_767_700_800_000

  private static let zoneChanges = [(-30, "Pacific/Auckland"), (-7, "America/New_York"), (7, "Asia/Tokyo")].map {
    days, identifier in
    Observation(
      id: "zone\(days)", source: .presence, at: noonOn6January + Int64(days) * day, sessionID: nil,
      data: .timezoneChanged(identifier: identifier))
  }

  private static let stored = StoredDay(
    observations: zoneChanges + [
      Observation(
        id: "run-1", source: .server, at: noonOn6January - 3 * day, sessionID: "ses_first", data: .runStarted),
      Observation(
        id: "run-2", source: .server, at: noonOn6January - 3 * day + 60_000, sessionID: "ses_first",
        data: .runEnded(outcome: .succeeded)),
    ], now: noonOn6January)

  private static let nothing = TimeRange(start: noonOn6January, end: noonOn6January)
  private static let dayBetweenTwoChanges = TimeRange(start: noonOn6January - 15 * day, end: noonOn6January - 14 * day)

  private func loaded(_ range: TimeRange) throws -> CalculationInput {
    let file = try TemporaryDatabase()
    let database = try file.open()
    try Self.stored.store(in: database)
    return try CalculationLoader(database: database)
      .calculationInput(range: range, now: Self.noonOn6January, config: nil)
  }

  @Test(arguments: [nothing, dayBetweenTwoChanges])
  func everyChangeOfTheTimeZoneIsLoadedForAnyRange(range: TimeRange) throws {
    let observations = try loaded(range).observations
    #expect(observations.filter { $0.data.kind == .timezoneChanged } == Self.zoneChanges)
  }

  @Test func anEmptyRangeTellsWhenADayAMonthBackWas() throws {
    let ranges = Facts.zones(observations: try loaded(Self.nothing).observations).range(of: "2025-12-09")
    #expect(ranges == Facts.zones(observations: Self.stored.observations).range(of: "2025-12-09"))
    #expect(ranges == [TimeRange(start: 1_765_191_600_000, end: 1_765_278_000_000)])
  }
}
