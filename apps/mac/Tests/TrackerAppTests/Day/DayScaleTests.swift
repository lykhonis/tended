import Foundation
import Testing
import TrackerCore

@testable import TrackerApp

@Suite struct DayScaleTests {
  private let scale = DayScale(range: InventedDay.range)

  @Test func aPlaceOnTheLaneIsAWholeMinuteOfTheDay() {
    #expect(scale.moment(at: 0.5) == InventedDay.at("12:00"))
    #expect(scale.moment(at: 0.50001) == InventedDay.at("12:00"))
    #expect(scale.moment(at: -1) == InventedDay.range.start && scale.moment(at: 2) == InventedDay.range.end)
    #expect(scale.fraction(of: InventedDay.at("06:00")) == 0.25)
  }

  @Test func aDragGivesItsRangeInEitherDirectionAndAtLeastAMinute() {
    let range = TimeRange(start: InventedDay.at("06:00"), end: InventedDay.at("12:00"))
    #expect(scale.range(from: 0.25, to: 0.5) == range && scale.range(from: 0.5, to: 0.25) == range)
    #expect(
      scale.range(from: 0.5, to: 0.5)
        == TimeRange(start: InventedDay.at("12:00"), end: InventedDay.at("12:01")))
    #expect(
      scale.range(from: 1, to: 1) == TimeRange(start: InventedDay.range.end - 60_000, end: InventedDay.range.end))
  }

  @Test func theHoursStandWhereTheClockShowsThem() throws {
    let time = LocalTime(locale: Locale(identifier: "en_GB"), timeZone: .gmt)
    #expect(scale.hours(time).map(\.label) == ["0", "3", "6", "9", "12", "15", "18", "21"])
    #expect(scale.hours(time).map(\.fraction) == [0, 0.125, 0.25, 0.375, 0.5, 0.625, 0.75, 0.875])
    let berlin = try #require(TimeZone(identifier: "Europe/Berlin"))
    let zones = ZoneHistory(changes: [ZoneChange(at: 0, identifier: "Europe/Berlin")])
    let shortDay = DayScale(range: try #require(zones.range(from: "2026-03-29", to: "2026-03-29")))
    let hours = shortDay.hours(LocalTime(locale: Locale(identifier: "en_GB"), timeZone: berlin))
    #expect(hours.map(\.label) == ["0", "3", "6", "9", "12", "15", "18", "21"])
    #expect(hours[1].fraction == 2.0 / 23)
  }

  @Test func daysFollowEachOtherOnTheCalendar() {
    #expect(CalendarDay.day("2026-02-28", plus: 1) == "2026-03-01")
    #expect(CalendarDay.day("2026-01-01", plus: -1) == "2025-12-31")
    #expect(CalendarDay.day(of: CalendarDay.noon(of: "2026-01-15")) == "2026-01-15")
  }
}
