import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct ZoneHistoryTests {
  private static let hour: Int64 = 3_600_000

  private func zones(_ changes: [(Moment, String)]) -> ZoneHistory {
    ZoneHistory(changes: changes.map { ZoneChange(at: $0.0.milliseconds, identifier: $0.1) })
  }

  private func range(_ start: Moment, _ end: Moment) -> TimeRange {
    TimeRange(start: start.milliseconds, end: end.milliseconds)
  }

  @Test func withoutAChangeDaysAreInGMT() {
    let history = zones([])
    #expect(history.day(at: Moment("23:59:59").milliseconds) == "2026-01-05")
    #expect(history.day(at: Moment("01-06 00:00").milliseconds) == "2026-01-06")
    #expect(history.day(at: 0) == "1970-01-01")
    #expect(history.range(of: "2026-01-05") == [range("00:00", "01-06 00:00")])
  }

  @Test func theFirstZoneAlsoAppliesBeforeItsChange() {
    let history = zones([("12:00", "Asia/Tokyo")])
    #expect(history.day(at: Moment("01-02 14:59:59").milliseconds) == "2026-01-02")
    #expect(history.day(at: Moment("01-02 15:00").milliseconds) == "2026-01-03")
    #expect(history.range(of: "2026-01-03") == [range("01-02 15:00", "01-03 15:00")])
  }

  @Test func aChangeAppliesFromItsMoment() {
    let history = zones([("01-01 00:00", "Asia/Tokyo"), ("16:00", "Europe/Lisbon")])
    #expect(history.day(at: Moment("15:59:59").milliseconds) == "2026-01-06")
    #expect(history.day(at: Moment("16:00").milliseconds) == "2026-01-05")
  }

  @Test func aDayThatComesTwiceHasTwoRanges() {
    let history = zones([("16:00", "Europe/Lisbon"), ("01-01 00:00", "Asia/Tokyo")])
    #expect(history.range(of: "2026-01-05") == [range("01-04 15:00", "15:00"), range("16:00", "01-06 00:00")])
    #expect(history.range(of: "2026-01-06") == [range("15:00", "16:00"), range("01-06 00:00", "01-07 00:00")])
  }

  @Test func aChangeWithinADayLeavesItOneRange() {
    let history = zones([("01-01 00:00", "Europe/Lisbon"), ("12:00", "Europe/Berlin")])
    #expect(history.range(of: "2026-01-05") == [range("00:00", "23:00")])
  }

  @Test func daysFollowTheChangesOfDaylightSavingTime() {
    let history = zones([("01-01 00:00", "Europe/Berlin")])
    #expect(history.day(at: Moment("03-28 22:59:59").milliseconds) == "2026-03-28")
    #expect(history.day(at: Moment("03-28 23:00").milliseconds) == "2026-03-29")
    #expect(history.day(at: Moment("03-29 21:59:59").milliseconds) == "2026-03-29")
    #expect(history.day(at: Moment("03-29 22:00").milliseconds) == "2026-03-30")
    #expect(history.range(of: "2026-03-29") == [range("03-28 23:00", "03-29 22:00")])
    #expect(history.range(of: "2026-10-25") == [range("10-24 22:00", "10-25 23:00")])
  }

  @Test func aDayCanStartAfterMidnight() {
    let history = zones([("01-01 00:00", "Africa/Cairo")])
    #expect(history.range(of: "2026-04-24") == [range("04-23 22:00", "04-24 21:00")])
  }

  @Test func aDayThatAZoneLeftOutHasNoMoments() {
    let history = zones([("01-01 00:00", "Pacific/Apia")])
    #expect(history.range(of: "2011-12-30").isEmpty)
    #expect(history.range(of: "2011-12-31").count == 1)
  }

  @Test(arguments: ["", "today", "2026-02-30", "2026-13-01"])
  func aTextThatIsNoDayHasNoMoments(day: LocalDay) {
    #expect(zones([]).range(of: day).isEmpty)
  }

  @Test func aZoneTheSystemDoesNotKnowChangesNothing() {
    let history = zones([("01-01 00:00", "Asia/Tokyo"), ("12:00", "Nowhere/Invented")])
    #expect(history.day(at: Moment("15:00").milliseconds) == "2026-01-06")
    #expect(zones([("12:00", "Nowhere/Invented")]).day(at: Moment("23:00").milliseconds) == "2026-01-05")
  }

  @Test func ofTwoChangesInOneMomentTheOneWithTheLaterIdentifierApplies() {
    var day = DayBuilder()
    day.add(.timezoneChanged(identifier: "Asia/Tokyo"), from: .presence, at: "12:00", id: "b")
    day.add(.timezoneChanged(identifier: "Europe/Lisbon"), from: .presence, at: "12:00", id: "a")
    for observations in [day.observations, day.observations.reversed()] {
      let history = Facts.zones(observations: observations)
      #expect(history.day(at: Moment("15:00").milliseconds) == "2026-01-06")
      #expect(history.day(at: Moment("01-02 15:00").milliseconds) == "2026-01-03")
    }
  }

  @Test(arguments: 0..<40 as Range<UInt64>)
  func theRangesOfADayHoldExactlyItsMoments(seed: UInt64) {
    var generator = SeededGenerator(seed: seed)
    let names = ["GMT", "Asia/Tokyo", "Europe/Berlin", "America/New_York", "Pacific/Kiritimati", "Pacific/Pago_Pago"]
    let start = Moment("03-26 00:00").milliseconds
    let changes = (0..<Int.random(in: 0...5, using: &generator)).map { _ in
      ZoneChange(
        at: start + Int64.random(in: 0..<120, using: &generator) * Self.hour,
        identifier: names[Int.random(in: 0..<names.count, using: &generator)])
    }
    let history = ZoneHistory(changes: changes)
    let reordered = ZoneHistory(changes: changes.shuffled(using: &generator))
    let days = (24...31).map { "2026-03-\($0)" }
    let ranges = days.map { history.range(of: $0) }
    for moment in stride(from: start - 24 * Self.hour, to: start + 96 * Self.hour, by: Int(Self.hour / 2)) {
      for instant in [moment, moment - 1] {
        let holding = zip(days, ranges).filter { $0.1.contains { $0.start <= instant && instant < $0.end } }.map(\.0)
        #expect(holding == [history.day(at: instant)])
        #expect(reordered.day(at: instant) == history.day(at: instant))
      }
    }
  }
}
