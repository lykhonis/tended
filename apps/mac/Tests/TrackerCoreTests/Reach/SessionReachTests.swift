import Testing
import TrackerCore

@Suite struct SessionReachTests {
  private func reach(_ session: String, _ day: DayBuilder, now: Moment = "01-05 12:00") -> TimeRange? {
    Calculation.reach(ofSession: session, in: day.input(from: "00:00", until: "01-31 00:00", now: now))
  }

  private func range(_ start: Moment, _ end: Moment) -> TimeRange {
    TimeRange(start: start.milliseconds, end: end.milliseconds)
  }

  @Test func theReachStartsOnTheFirstDayOfTheSessionAndEndsOnTheDayOfNow() {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/a", at: "01-02 10:00")
    day.prompt("ses-a", at: "01-05 09:00")
    #expect(reach("ses-a", day) == range("01-02 00:00", "01-06 00:00"))
  }

  @Test func theEarliestObservationOfASubagentCountsWhenItsTopLevelSessionIsNamed() {
    var day = DayBuilder()
    day.seen("ses-top", folder: "/work/a", at: "01-04 09:00")
    day.seen("ses-sub", parent: "ses-top", at: "01-02 10:00")
    day.prompt("ses-top", at: "01-05 09:00")
    #expect(reach("ses-top", day) == range("01-02 00:00", "01-06 00:00"))
  }

  @Test func theEarliestObservationOfTheTopLevelSessionCountsWhenASubagentIsNamed() {
    var day = DayBuilder()
    day.seen("ses-top", folder: "/work/a", at: "01-02 10:00")
    day.seen("ses-sub", parent: "ses-top", at: "01-04 09:00")
    day.prompt("ses-sub", at: "01-05 09:00")
    #expect(reach("ses-sub", day) == range("01-02 00:00", "01-06 00:00"))
  }

  @Test func observationsOfAnotherFamilyDoNotCount() {
    var day = DayBuilder()
    day.seen("ses-other", folder: "/work/b", at: "01-01 10:00")
    day.seen("ses-a", folder: "/work/a", at: "01-04 10:00")
    #expect(reach("ses-a", day) == range("01-04 00:00", "01-06 00:00"))
  }

  @Test func aSessionOnlyOnTheDayOfNowGivesThatDay() {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/a", at: "01-05 08:00")
    #expect(reach("ses-a", day, now: "01-05 12:00") == range("01-05 00:00", "01-06 00:00"))
  }

  @Test func aSessionWithNoObservationInTheInputGivesNil() {
    var day = DayBuilder()
    day.seen("ses-other", folder: "/work/b", at: "01-04 10:00")
    #expect(reach("ses-a", day) == nil)
  }

  @Test func theStartIsOfTheFirstZoneAndTheEndOfTheZoneOfNow() {
    var day = DayBuilder()
    day.add(.timezoneChanged(identifier: "Asia/Tokyo"), at: "01-01 00:00")
    day.add(.timezoneChanged(identifier: "Europe/Lisbon"), at: "01-04 00:00")
    day.seen("ses-a", folder: "/work/a", at: "01-02 20:00")
    day.prompt("ses-a", at: "01-05 12:00")
    #expect(reach("ses-a", day, now: "01-05 12:00") == range("01-02 15:00", "01-06 00:00"))
  }

  @Test func aFamilyThatLiesAfterNowGivesTheRangeFromItsFirstDayToItsLastDay() {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/a", at: "01-06 10:00")
    day.prompt("ses-a", at: "01-08 09:00")
    #expect(reach("ses-a", day, now: "01-05 12:00") == range("01-06 00:00", "01-09 00:00"))
  }

  @Test func aFamilyThatStartsBeforeNowAndEndsAfterItEndsWithItsLastDay() {
    var day = DayBuilder()
    day.seen("ses-a", folder: "/work/a", at: "01-02 10:00")
    day.prompt("ses-a", at: "01-08 09:00")
    #expect(reach("ses-a", day, now: "01-05 12:00") == range("01-02 00:00", "01-09 00:00"))
  }

  /// The first day comes twice, because the zone goes back over midnight on it, and so does the last day.
  @Test func aDayThatComesTwiceAtBothEndsTakesTheFirstRangeOfTheFirstDayAndTheLastOfTheLast() {
    var day = DayBuilder()
    day.add(.timezoneChanged(identifier: "Asia/Tokyo"), at: "01-01 00:00")
    day.add(.timezoneChanged(identifier: "Europe/Lisbon"), at: "01-02 16:00")
    day.add(.timezoneChanged(identifier: "Asia/Tokyo"), at: "01-04 12:00")
    day.add(.timezoneChanged(identifier: "Europe/Lisbon"), at: "01-05 16:00")
    day.seen("ses-a", folder: "/work/a", at: "01-02 10:00")
    day.prompt("ses-a", at: "01-05 17:00")
    #expect(reach("ses-a", day, now: "01-05 18:00") == range("01-01 15:00", "01-06 00:00"))
  }
}
