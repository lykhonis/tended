import Testing
import TrackerCore

/// Two neighbouring rules that both apply, and which of them wins.
@Suite struct RuleOrderTests {
  /// Client A's session in front and the owner typing from 10:00 to 10:10.
  private func day() -> DayBuilder {
    var day = SampleRules.day()
    day.inFront("ses-a", from: "10:00", until: "10:30")
    day.busy(from: "10:00", until: "10:10")
    return day
  }

  private let onA = Row("10:00", "10:10", .sessionInFront, "ses-a", SampleRules.clientA)

  @Test func oneBeforeTwo() {
    var day = day()
    day.lock(from: "09:00", until: "12:00")
    #expect(day.attention().isEmpty)
    day.correct("cor-1", to: "client-b", from: "10:00", until: "10:05", created: "20:00")
    #expect(day.attention().rows == [Row("10:00", "10:05", .correction, nil, SampleRules.clientB)])
  }

  @Test func aCorrectionOfTheTurnDoesNotRankAboveALock() {
    var day = day()
    day.lock(from: "09:00", until: "12:00")
    day.correct("cor-1", to: "client-b", session: "ses-a", created: "20:00")
    #expect(day.attention().isEmpty)
  }

  @Test func oneBeforeThree() {
    var day = day()
    day.pin("client-b", at: "10:00")
    day.add(.pinEnded, from: .manual, at: "10:10")
    day.correct("cor-1", to: "client-a", project: "website", from: "10:00", until: "10:10", created: "20:00")
    #expect(day.attention().rows == [Row("10:00", "10:10", .correction, nil, SampleRules.website)])
  }

  @Test func theCorrectionThatDecidedTheTurnSkipsThePin() {
    var day = day()
    day.pin("client-b", at: "10:00")
    #expect(day.attention(until: "10:10").rows == [Row("10:00", "10:10", .pin, nil, SampleRules.clientB)])
    day.correct("cor-1", to: "client-a", project: "website", session: "ses-a", created: "20:00")
    #expect(
      day.attention(until: "10:10").rows == [Row("10:00", "10:10", .sessionInFront, "ses-a", SampleRules.website)])
  }

  /// Without a session in front, the pin counts again.
  @Test func thePinIsSkippedOnlyWhileThatSessionIsInFront() {
    var day = day()
    day.pin("client-b", at: "10:00")
    day.view(nil, .notFocused, at: "10:05:30")
    day.correct("cor-1", to: "client-a", session: "ses-a", created: "20:00")
    #expect(
      day.attention(until: "10:06").rows == [
        Row("10:00", "10:05:30", .sessionInFront, "ses-a", SampleRules.clientA),
        Row("10:05:30", "10:06", .pin, nil, SampleRules.clientB),
      ])
  }

  @Test func ofTheCorrectionsOfTheMomentAndOfTheTurnTheOneCreatedLastDecides() {
    for (turn, moment) in [("20:00", "21:00"), ("21:00", "20:00")] as [(Moment, Moment)] {
      for client in ["client-b", nil] {
        var day = day()
        day.correct("cor-1", to: "client-a", project: "website", session: "ses-a", created: turn)
        day.correct("cor-2", to: client, from: "10:00", until: "10:10", created: moment)
        let ofTurn = Row("10:00", "10:10", .sessionInFront, "ses-a", SampleRules.website)
        let ofMoment = client == nil ? [] : [Row("10:00", "10:10", .correction, nil, SampleRules.clientB)]
        #expect(day.attention().rows == (turn.milliseconds < moment.milliseconds ? ofMoment : [ofTurn]))
      }
    }
  }

  @Test func ofTwoCreatedInOneMomentTheOneWithTheLaterIdentifierDecides() {
    for (turn, moment) in [("cor-1", "cor-2"), ("cor-2", "cor-1")] {
      var day = day()
      day.correct(turn, to: "client-a", session: "ses-a", created: "20:00")
      day.correct(moment, to: "client-b", from: "10:00", until: "10:10", created: "20:00")
      let expected = moment == "cor-2" ? Row("10:00", "10:10", .correction, nil, SampleRules.clientB) : onA
      #expect(day.attention().rows == [expected])
    }
  }

  /// It gives the turns that start in its range to the client, and no moment after it.
  @Test func aTimeRangeThatDecidedTheTurnGivesNoAttentionAfterItsEnd() {
    var day = day()
    day.prompt("ses-a", at: "10:02")
    day.pin("client-a", at: "10:03")
    day.correct("cor-1", to: "client-b", from: "10:02", until: "10:04", created: "20:00")
    #expect(
      day.attention(until: "10:30").rows == [
        Row("10:00", "10:02", .sessionInFront, "ses-a", SampleRules.clientA),
        Row("10:02", "10:04", .correction, nil, SampleRules.clientB),
        Row("10:04", "10:10", .sessionInFront, "ses-a", SampleRules.clientB),
      ])
  }

  @Test func twoBeforeThree() {
    var day = day()
    day.pin("client-b", at: "10:00")
    day.pause(from: "10:02", until: "10:08")
    #expect(
      day.attention(until: "10:10").rows == [
        Row("10:00", "10:02", .pin, nil, SampleRules.clientB), Row("10:08", "10:10", .pin, nil, SampleRules.clientB),
      ])
  }

  @Test func threeBeforeFour() {
    var day = day()
    day.pin("client-b", at: "10:00")
    day.add(.pinEnded, from: .manual, at: "10:04")
    #expect(
      day.attention().rows == [
        Row("10:00", "10:04", .pin, nil, SampleRules.clientB),
        Row("10:04", "10:10", .sessionInFront, "ses-a", SampleRules.clientA),
      ])
  }

  @Test func fourBeforeFive() {
    var day = day()
    day.agentRun("ses-a", from: "10:00", until: "10:10")
    #expect(day.attention().rows == [onA])
  }

  @Test func fiveBeforeSix() {
    var day = day()
    day.response("ses-a", tokens: 3000, at: "10:11")
    day.agentRun("ses-a", from: "10:12", until: "10:14")
    #expect(
      day.attention(from: "10:10").rows == [
        Row("10:11", "10:12", .reading, "ses-a", SampleRules.clientA),
        .wait("10:12", "10:14", "ses-a", SampleRules.clientA),
        Row("10:14", "10:19", .reading, "ses-a", SampleRules.clientA),
      ])
  }

  @Test func fiveBeforeSeven() {
    var day = day()
    day.view("ses-a", .notFocused, at: "10:05")
    day.agentRun("ses-a", from: "10:05", until: "10:07")
    // The signs of life after the lost focus come from a terminal that has it again.
    #expect(
      day.attention(until: "10:06").rows == [
        Row("10:00", "10:05", .sessionInFront, "ses-a", SampleRules.clientA),
        .wait("10:05", "10:06", "ses-a", SampleRules.clientA),
      ])
  }

  /// Reading needs an idle owner and a session in front, `elsewhere` a present one and none in front.
  @Test func sixAndSevenNeverMeet() {
    var day = SampleRules.day()
    day.view("ses-a", at: "10:00")
    day.input("10:00", "10:01")
    day.response("ses-a", tokens: 3000, at: "10:01:30")
    day.view("ses-a", .notFocused, at: "10:02")
    day.input("10:06", "10:07")
    #expect(
      day.attention(from: "10:01").rows == [
        Row("10:01:30", "10:02", .reading, "ses-a", SampleRules.clientA), .elsewhere("10:06", "10:07"),
      ])
  }

  @Test func sevenBeforeEight() {
    var day = SampleRules.day()
    day.input("10:00", "10:01", "10:10")
    #expect(day.attention().rows == [.elsewhere("10:00", "10:01")])
  }
}
