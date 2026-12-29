import Foundation
import Testing
import TrackerCore

@testable import TrackerApp

@Suite struct RibbonTests {
  /// 15 January 2026, 10:00 UTC.
  private let now: Int64 = 1_768_471_200_000

  private func ribbon(_ minutes: [Int64], locale: String = "en_GB") throws -> Ribbon {
    let zone = try #require(TimeZone(secondsFromGMT: 0))
    let day = ActivityDay(containing: now, timeZone: zone)
    return Ribbon(
      day.activity(inputMinutes: minutes), current: day.halfHour(at: now),
      time: LocalTime(locale: Locale(identifier: locale), timeZone: zone))
  }

  @Test func theStrengthFollowsTheMinutesAndOneMinuteIsAlreadySeen() throws {
    let bars = try [0, 1, 10, 20, 30].map { count in
      try ribbon((0..<count).map { now + Int64($0) * 60_000 }).bars[20]
    }
    #expect(bars[0] == 0)
    #expect(bars[1] > 0.25)
    #expect(bars == bars.sorted() && Set(bars).count == bars.count)
    #expect(bars[4] == 1)
  }

  @Test func theCurrentHalfHourIsMarkedAlsoWithoutActivity() throws {
    let ribbon = try ribbon([])
    #expect(ribbon.current == 20)
    #expect(ribbon.bars.count == 48 && ribbon.bars.allSatisfy { $0 == 0 })
    #expect(ribbon.sentence == "No recorded activity today")
  }

  @Test func oneSentenceTellsItAll() throws {
    let recorded = [now - 3_600_000, now, now + 60_000]
    #expect(try ribbon(recorded).sentence == "Recorded activity today from 09:00 to 10:01, 3 active minutes")
    #expect(try ribbon([now]).sentence == "Recorded activity today at 10:00, 1 active minute")
  }

  @Test(arguments: [("de_DE", ["0", "6", "12", "18", "24"]), ("en_US", ["12 AM", "6 AM", "12 PM", "6 PM", "12 AM"])])
  func theHoursAreThoseOfTheViewersClock(locale: String, labels: [String]) throws {
    // The system separates the number with a narrow space.
    let shown = try ribbon([], locale: locale).labels.map { $0.replacing("\u{202F}", with: " ") }
    #expect(shown == labels)
  }
}
