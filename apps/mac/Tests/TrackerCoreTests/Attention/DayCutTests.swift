import Testing
import TrackerCore

@Suite struct DayCutTests {
  private func corrected(_ start: Moment, _ end: Moment) -> Row {
    Row(start, end, .correction, nil, SampleRules.clientB)
  }

  @Test func aSegmentIsCutAtLocalMidnight() {
    var day = SampleRules.day()
    day.correct("cor-1", to: "client-b", from: "23:00", until: "01-07 01:00", created: "20:00")
    #expect(
      day.attention().map(Row.init) == [
        corrected("23:00", "01-06 00:00"), corrected("01-06 00:00", "01-07 00:00"),
        corrected("01-07 00:00", "01-07 01:00"),
      ])
  }

  /// Midnight in Tokyo is 15:00 GMT. At 20:00 GMT it is the sixth there and becomes the fifth again in GMT.
  @Test func theCutsFollowTheTimeZoneInEffect() {
    var day = SampleRules.day()
    day.add(.timezoneChanged(identifier: "Asia/Tokyo"), from: .presence, at: "08:00")
    day.add(.timezoneChanged(identifier: "GMT"), from: .presence, at: "20:00")
    day.correct("cor-1", to: "client-b", from: "14:00", until: "01-06 01:00", created: "20:00")
    #expect(
      day.attention().map(Row.init) == [
        corrected("14:00", "15:00"), corrected("15:00", "20:00"), corrected("20:00", "01-06 00:00"),
        corrected("01-06 00:00", "01-06 01:00"),
      ])
  }

  @Test func aChangeOfTheTimeZoneWithinADayCutsNothing() {
    var day = SampleRules.day()
    day.add(.timezoneChanged(identifier: "GMT"), from: .presence, at: "08:00")
    day.add(.timezoneChanged(identifier: "Europe/Berlin"), from: .presence, at: "12:00")
    day.correct("cor-1", to: "client-b", from: "11:00", until: "13:00", created: "20:00")
    #expect(day.attention().map(Row.init) == [corrected("11:00", "13:00")])
  }

  @Test func aTurnAndAPinFromTheDayBeforeTheRangeCount() {
    var day = SampleRules.day()
    day.pin("client-b", at: "21:00", id: "pin")
    day.prompt("ses-a", at: "22:00")
    day.inFront("ses-a", from: "01-06 09:00", until: "01-06 09:10")
    day.busy(from: "01-06 09:00", until: "01-06 09:10")
    #expect(
      day.attention(from: "01-06 09:00", until: "01-06 09:10").rows == [
        Row("01-06 09:00", "01-06 09:10", .pin, nil, SampleRules.clientB)
      ])
    day.add(.pinEnded, from: .manual, at: "23:00")
    let segments = day.attention(from: "01-06 09:00", until: "01-06 09:10")
    #expect(segments.rows == [Row("01-06 09:00", "01-06 09:10", .sessionInFront, "ses-a", SampleRules.clientB)])
    #expect(segments.allSatisfy { $0.evidence.contains("pin") })
  }
}
