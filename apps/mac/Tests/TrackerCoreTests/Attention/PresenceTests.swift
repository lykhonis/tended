import Testing
import TrackerCore

@Suite struct PresenceTests {
  /// Session of client A in front throughout, a prompt at 10:02:30 and a run of five minutes.
  private func workedExample(tokens: Int?) -> DayBuilder {
    var day = SampleRules.day()
    day.inFront("ses-a", from: "10:00", until: "10:15")
    day.input("10:00", "10:02:30", "10:09", "10:10")
    day.prompt("ses-a", at: "10:02:30")
    day.agentRun("ses-a", from: "10:02:30", until: "10:07:30")
    if let tokens { day.response("ses-a", tokens: tokens, at: "10:07:30") }
    return day
  }

  @Test func theWorkedExampleWithAResponse() {
    #expect(
      workedExample(tokens: 2000).attention().map(Row.init) == [
        Row("10:00", "10:02:30", .sessionInFront, "ses-a", SampleRules.clientA),
        .wait("10:02:30", "10:07:30", "ses-a", SampleRules.clientA),
        Row("10:07:30", "10:08:30", .reading, "ses-a", SampleRules.clientA),
        Row("10:09", "10:10", .sessionInFront, "ses-a", SampleRules.clientA),
      ])
  }

  @Test func theWorkedExampleWithoutAResponse() {
    #expect(
      workedExample(tokens: nil).attention().map(Row.init) == [
        Row("10:00", "10:02:30", .sessionInFront, "ses-a", SampleRules.clientA),
        .wait("10:02:30", "10:07:30", "ses-a", SampleRules.clientA),
        Row("10:09", "10:10", .sessionInFront, "ses-a", SampleRules.clientA),
      ])
  }

  private func dayInFront() -> DayBuilder {
    var day = SampleRules.day()
    day.inFront("ses-a", from: "10:00", until: "10:30")
    return day
  }

  @Test func aGapOfExactlyTheLimitCountsInFull() {
    var day = dayInFront()
    day.input("10:00", "10:03")
    #expect(day.attention().rows == [Row("10:00", "10:03", .sessionInFront, "ses-a", SampleRules.clientA)])
  }

  @Test func aLongerGapEndsAttentionAtTheEarlierInput() {
    var day = dayInFront()
    day.input("10:00", "10:01", "10:04:01", "10:05")
    #expect(
      day.attention().rows == [
        Row("10:00", "10:01", .sessionInFront, "ses-a", SampleRules.clientA),
        Row("10:04:01", "10:05", .sessionInFront, "ses-a", SampleRules.clientA),
      ])
  }

  @Test func atNowTheTimeSinceTheLastInputCountsWhileItIsWithinTheLimit() {
    var day = dayInFront()
    day.input("10:00", "10:01")
    #expect(
      day.attention(now: "10:04").rows == [Row("10:00", "10:04", .sessionInFront, "ses-a", SampleRules.clientA)])
    #expect(
      day.attention(now: "10:04:01").rows == [Row("10:00", "10:01", .sessionInFront, "ses-a", SampleRules.clientA)])
  }

  @Test func whatIsRecordedAfterNowHasNotHappenedYet() {
    var day = dayInFront()
    day.input("10:00", "10:01", "10:02:30")
    // The minute of the last input has begun, and its input has not come yet.
    #expect(
      day.attention(now: "10:02:10").rows == [Row("10:00", "10:02:10", .sessionInFront, "ses-a", SampleRules.clientA)])
    day.correct("cor-1", to: "client-b", from: "10:01", until: "12:00", created: "10:01")
    #expect(day.attention(now: "10:02").last?.range.end == Moment("10:02").milliseconds)
  }

  /// The gap from 23:59 to 00:02 starts on the day with the shorter limit, the one from 00:02 on the other.
  @Test func theLocalDayOfTheEarlierInputDecidesTheLimit() {
    var day = SampleRules.day()
    day.config = ConfigHistory(versions: [
      version(1, document(settings: .attention(idle: 120), SampleRules.rules.clients), from: "2026-01-01"),
      version(2, document(settings: .attention(idle: 240), SampleRules.rules.clients), from: "2026-01-06"),
    ])
    day.inFront("ses-a", from: "23:50", until: "01-06 00:20")
    day.input("23:59", "01-06 00:02", "01-06 00:06")
    #expect(
      day.attention().rows == [Row("01-06 00:02", "01-06 00:06", .sessionInFront, "ses-a", SampleRules.clientA)])
  }

  @Test func onlyWhatLiesInTheRangeIsReturned() {
    var day = dayInFront()
    day.busy(from: "10:00", until: "10:10")
    #expect(
      day.attention(from: "10:02:30", until: "10:05:30").rows == [
        Row("10:02:30", "10:05:30", .sessionInFront, "ses-a", SampleRules.clientA)
      ])
    #expect(day.attention(from: "10:10").isEmpty)
    #expect(day.attention(until: "10:00").isEmpty)
    #expect(day.attention(from: "10:05", until: "10:05").isEmpty)
  }
}
