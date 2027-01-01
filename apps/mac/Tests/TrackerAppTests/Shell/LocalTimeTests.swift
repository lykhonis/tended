import Foundation
import Testing
import TrackerCore

@testable import TrackerApp

@Suite struct LocalTimeTests {
  private let time = LocalTime(locale: Locale(identifier: "en_GB"), timeZone: .gmt)
  private let oneOClockInTheNight: Int64 = 1_767_920_400_000

  @Test(arguments: [(0, "0s"), (59_999, "59s"), (60_000, "1m"), (3_599_999, "59m"), (4_440_000, "1h 14m")])
  func aDurationIsAsShortAsItGoes(milliseconds: Int64, words: String) {
    #expect(time.duration(milliseconds) == words)
  }

  @Test(arguments: [(0, "0:00"), (376, "6:16"), (3599, "59:59"), (3600, "1:00:00"), (36_005, "10:00:05")])
  func aCounterTellsTheSeconds(seconds: Int, words: String) {
    #expect(time.counter(seconds) == words)
  }

  @Test(arguments: [("en_GB", "9 Jan 2026"), ("en_US", "Jan 9, 2026")])
  func aDayHasItsMonthInWordsAndItsYearInTheOrderOfTheLocale(locale: String, words: String) {
    #expect(LocalTime(locale: Locale(identifier: locale), timeZone: .gmt).day(oneOClockInTheNight) == words)
  }

  @Test(arguments: [
    ("en_GB", "2026-01-09", "9 Jan 2026"), ("en_US", "2026-01-09", "Jan 9, 2026"),
    ("en_GB", "2026-02-30", "2026-02-30"),
  ])
  func aNamedDayReadsAsTheDayOfAMoment(locale: String, day: LocalDay, words: String) throws {
    let zone = try #require(TimeZone(secondsFromGMT: -10 * 3600))
    #expect(LocalTime(locale: Locale(identifier: locale), timeZone: zone).day(day) == words)
  }

  @Test(arguments: [(-3 * 3600, "8 Jan 2026"), (0, "9 Jan 2026")])
  func aMomentIsOnTheDayOfTheTimeZone(offset: Int, words: String) throws {
    let zone = try #require(TimeZone(secondsFromGMT: offset))
    #expect(LocalTime(locale: Locale(identifier: "en_GB"), timeZone: zone).day(oneOClockInTheNight) == words)
  }
}
