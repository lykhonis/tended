import Foundation
import Testing
import TrackerCore

@Suite struct ActivityDayTests {
  private func instant(_ text: String) throws -> Int64 {
    Int64(try Date(text, strategy: .iso8601).timeIntervalSince1970) * 1000
  }

  private func day(_ containing: String, _ zone: String) throws -> ActivityDay {
    ActivityDay(containing: try instant(containing), timeZone: try #require(TimeZone(identifier: zone)))
  }

  /// `count` minutes in a row.
  private func minutes(from start: String, _ count: Int) throws -> [Int64] {
    let start = try instant(start)
    return (0..<count).map { start + Int64($0) * 60_000 }
  }

  @Test func aDayWithoutDataHasFortyEightEmptyHalfHours() throws {
    let activity = try day("2026-03-10T12:00:00Z", "UTC").activity(inputMinutes: [])
    #expect(activity.minutes == Array(repeating: 0, count: 48))
    #expect(activity.total == 0)
    #expect(activity.firstAt == nil && activity.lastAt == nil)
  }

  @Test func aFullHalfHourHasThirtyMinutes() throws {
    let recorded = try minutes(from: "2026-03-10T09:30:00Z", 30)
    let activity = try day("2026-03-10T12:00:00Z", "UTC").activity(inputMinutes: recorded)
    #expect(activity.minutes[19] == 30)
    #expect(activity.total == 30)
    #expect(activity.firstAt == recorded.first && activity.lastAt == recorded.last)
  }

  @Test func theMinuteAtAnEdgeBelongsToTheHalfHourItStarts() throws {
    let recorded = try minutes(from: "2026-03-10T09:28:00Z", 4)
    let activity = try day("2026-03-10T12:00:00Z", "UTC").activity(inputMinutes: recorded)
    #expect(activity.minutes[18] == 2)
    #expect(activity.minutes[19] == 2)
  }

  @Test func aRangeCountsEveryMinuteItTouchesOnThisDay() throws {
    func range(_ start: String, _ end: String) throws -> TimeRange {
      TimeRange(start: try instant(start), end: try instant(end))
    }
    let activity = try day("2026-03-10T12:00:00Z", "UTC").activity(during: [
      range("2026-03-09T23:58:00Z", "2026-03-10T00:01:00Z"), range("2026-03-10T09:29:30Z", "2026-03-10T09:31:01Z"),
      range("2026-03-10T09:29:50Z", "2026-03-10T09:30:00Z"),
    ])
    #expect(activity.minutes[0] == 1)
    #expect(activity.minutes[18] == 1)
    #expect(activity.minutes[19] == 2)
    #expect(activity.total == 4)
  }

  @Test func midnightStartsTheDayAndTheNextOneIsNotPartOfIt() throws {
    let day = try day("2026-03-10T12:00:00Z", "Europe/Berlin")
    #expect(
      day.range == TimeRange(start: try instant("2026-03-09T23:00:00Z"), end: try instant("2026-03-10T23:00:00Z")))
    let recorded = try minutes(from: "2026-03-09T22:58:00Z", 4) + minutes(from: "2026-03-10T22:59:00Z", 3)
    let activity = day.activity(inputMinutes: recorded)
    #expect(activity.minutes[0] == 2)
    #expect(activity.minutes[47] == 1)
    #expect(activity.total == 3)
  }

  @Test func aMinuteThatIsGivenTwiceCountsOnceInAnyOrder() throws {
    let recorded = try minutes(from: "2026-03-10T09:00:00Z", 3)
    let activity = try day("2026-03-10T12:00:00Z", "UTC")
      .activity(inputMinutes: recorded.reversed() + recorded.map { $0 + 30_000 })
    #expect(activity.total == 3)
    #expect(activity.firstAt == recorded.first && activity.lastAt == recorded.last)
  }

  @Test func onADayOfTwentyThreeHoursTheSkippedHourStaysEmpty() throws {
    // On 29 March 2026 the clocks in Berlin go from 2:00 to 3:00.
    let day = try day("2026-03-29T12:00:00Z", "Europe/Berlin")
    #expect(day.range.end - day.range.start == 23 * 3_600_000)
    let activity = day.activity(inputMinutes: try minutes(from: "2026-03-29T00:30:00Z", 60))
    #expect(activity.minutes[3] == 30)
    #expect(activity.minutes[4] == 0 && activity.minutes[5] == 0)
    #expect(activity.minutes[6] == 30)
  }

  @Test func onADayOfTwentyFiveHoursTheRepeatedHourCountsTwice() throws {
    // On 25 October 2026 the clocks in Berlin go from 3:00 back to 2:00.
    let day = try day("2026-10-25T12:00:00Z", "Europe/Berlin")
    #expect(day.range.end - day.range.start == 25 * 3_600_000)
    let activity = day.activity(inputMinutes: try minutes(from: "2026-10-25T00:00:00Z", 120))
    #expect(activity.minutes[4] == 60 && activity.minutes[5] == 60)
    #expect(activity.total == 120)
  }

  @Test func afterAChangeOfTimeZoneTheWholeDayIsShownInTheNewOne() throws {
    let recorded = try minutes(from: "2026-03-10T08:00:00Z", 30)
    let before = try day("2026-03-10T12:00:00Z", "Europe/Berlin").activity(inputMinutes: recorded)
    let after = try day("2026-03-10T12:00:00Z", "America/New_York").activity(inputMinutes: recorded)
    #expect(before.minutes[18] == 30)
    #expect(after.minutes[8] == 30)
    #expect(after.total == before.total)
  }

  @Test(arguments: [("2026-03-10T00:00:00Z", 0), ("2026-03-10T00:29:59Z", 0), ("2026-03-10T23:30:00Z", 47)])
  func eachMomentHasItsHalfHour(moment: String, halfHour: Int) throws {
    #expect(try day("2026-03-10T12:00:00Z", "UTC").halfHour(at: try instant(moment)) == halfHour)
  }

  @Test func aMomentOfAnotherDayHasNone() throws {
    #expect(try day("2026-03-10T12:00:00Z", "UTC").halfHour(at: try instant("2026-03-11T00:00:00Z")) == nil)
  }

  @Test(arguments: ["2026-03-10T10:15:00Z", "2026-03-10T10:15:59Z"])
  func aPlaceIsThatOfItsWholeMinute(moment: String) throws {
    #expect(try day("2026-03-10T12:00:00Z", "UTC").place(at: try instant(moment)) == 20.5)
  }

  @Test func aMomentOfAnotherDayHasNoPlace() throws {
    let day = try day("2026-03-10T12:00:00Z", "UTC")
    #expect(day.place(at: try instant("2026-03-11T00:00:00Z")) == nil)
    #expect(day.place(at: try instant("2026-03-09T23:59:59Z")) == nil)
  }

  @Test(arguments: [
    ("2026-03-10T12:00:00Z", "UTC"), ("2026-03-29T12:00:00Z", "Europe/Berlin"),
    ("2026-10-25T12:00:00Z", "Europe/Berlin"), ("2026-03-08T12:00:00Z", "America/New_York"),
    ("2026-11-01T12:00:00Z", "America/New_York"),
  ])
  func theWholeMinuteDecidesThePlaceOnEveryClock(moment: String, zone: String) throws {
    let day = try day(moment, zone)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: zone))
    for start in stride(from: day.range.start, to: day.range.end, by: 60_000) {
      let clock = calendar.dateComponents([.hour, .minute], from: Date(milliseconds: start))
      let hour = try #require(clock.hour)
      let minute = try #require(clock.minute)
      let place = try #require(day.place(at: start))
      #expect(place == Double(hour * 2) + Double(minute) / 30, "\(hour):\(minute)")
      #expect(Int(place) == day.halfHour(at: start), "\(hour):\(minute)")
      #expect(day.place(at: start + 59_999) == place, "\(hour):\(minute)")
    }
  }

  @Test(arguments: [(2, 3), (4, 5), (8, 10)])
  func theMinutesWhereAFractionTimesThirtyFallsBelowTheWholeHaveTheirPlace(hour: Int, minute: Int) throws {
    let day = try day("2026-03-10T12:00:00Z", "UTC")
    let start = day.range.start + Int64(hour * 60 + minute) * 60_000
    #expect(try #require(day.place(at: start)) == Double(hour * 2) + Double(minute) / 30)
  }
}
