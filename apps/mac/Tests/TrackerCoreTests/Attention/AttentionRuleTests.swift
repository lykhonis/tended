import Testing
import TrackerCore

/// Each rule alone, where the app was running.
@Suite struct AttentionRuleTests {
  @Test func aCorrectionOfATimeRangeGivesItToTheClientWhateverWasSeen() {
    var day = SampleRules.day()
    day.correct("cor-1", to: "client-b", project: "app", from: "10:00", until: "11:00", created: "20:00")
    let segments = day.attention()
    let target = Target.client(clientID: "client-b", projectID: "app")
    #expect(segments.map(Row.init) == [Row("10:00", "11:00", .correction, nil, target)])
    #expect(segments.map(\.evidence) == [["cor-1"]])
  }

  @Test func anExcludedTimeRangeGivesNothing() {
    var day = SampleRules.day()
    day.busy(from: "10:00", until: "10:10")
    day.correct("cor-1", to: nil, from: "10:02", until: "10:05", created: "20:00")
    #expect(day.attention().rows == [.elsewhere("10:00", "10:02"), .elsewhere("10:05", "10:10")])
  }

  @Test func ofTwoTimeRangesTheOneCreatedLastDecides() {
    for (first, second) in [("client-a", "client-b"), ("client-b", "client-a")] {
      var day = SampleRules.day()
      day.correct("cor-2", to: second, from: "10:30", until: "11:30", created: "20:01")
      day.correct("cor-1", to: first, from: "10:00", until: "11:00", created: "20:00")
      func row(_ start: Moment, _ end: Moment, _ client: String) -> Row {
        Row(start, end, .correction, nil, .client(clientID: client, projectID: nil))
      }
      #expect(day.attention().rows == [row("10:00", "10:30", first), row("10:30", "11:30", second)])
    }
  }

  @Test func correctionsThatAreTakenBackOrIncompleteDoNothing() {
    var day = SampleRules.day()
    day.correct("cor-1", to: "client-b", from: "10:00", until: "11:00", created: "20:00", reverted: "21:00")
    day.correct("cor-2", to: "client-b", from: "10:00", created: "20:00")
    day.correct("cor-3", to: "client-b", until: "11:00", created: "20:00")
    day.correct("cor-4", to: "client-b", created: "20:00")
    day.correct("cor-5", to: "client-b", session: "ses-a", from: "10:00", until: "11:00", created: "20:00")
    #expect(day.attention().isEmpty)
  }

  @Test func aCorrectionWithoutAClientDoesNotHideAnOlderOne() {
    var day = SampleRules.day()
    day.correct("cor-1", to: "client-b", from: "10:00", until: "11:00", created: "19:00")
    day.assignToNoClient("cor-2", from: "10:00", until: "11:00", created: "20:00")
    #expect(day.attention().rows == [Row("10:00", "11:00", .correction, nil, SampleRules.clientB)])
  }

  @Test func aLockedScreenASleepAndAPauseGiveNothing() {
    for (start, end) in [
      (.screenLocked, .screenUnlocked), (.systemSlept, .systemWoke), (.pauseStarted, .pauseEnded),
    ] as [(ObservationData, ObservationData)] {
      var day = SampleRules.day()
      day.busy(from: "10:00", until: "10:20")
      let source: ObservationSource = start == .pauseStarted ? .manual : .presence
      day.add(start, from: source, at: "10:05")
      day.add(end, from: source, at: "10:15")
      #expect(day.attention().rows == [.elsewhere("10:00", "10:05"), .elsewhere("10:15", "10:20")])
    }
  }

  @Test func aLockWithoutAnUnlockEndsWithTheRunOfTheApp() {
    var day = SampleRules.day()
    day.appRuns = [DayBuilder.run(from: "09:00", alive: "10:10"), DayBuilder.run(from: "10:12", stopped: "18:00")]
    day.busy(from: "10:00", until: "10:20")
    day.lock(from: "10:05")
    #expect(day.attention().rows == [.elsewhere("10:00", "10:05"), .elsewhere("10:12", "10:20")])
  }

  @Test func aLockGoesOnAcrossARestartOfTheAppUntilItsUnlock() {
    for firstRun in [DayBuilder.run(from: "09:00", alive: "10:03"), DayBuilder.run(from: "09:00", stopped: "10:03")] {
      var day = SampleRules.day()
      day.appRuns = [firstRun, DayBuilder.run(from: "10:04", stopped: "18:00")]
      day.view("ses-a", at: "09:59")
      day.input("09:59", "10:00")
      day.agentRun("ses-a", from: "09:59", until: "11:30")
      day.lock(from: "10:01", until: "10:50")
      day.input("10:50", "10:51")
      #expect(
        day.attention(from: "10:00").rows == [
          .wait("10:00", "10:01", "ses-a", SampleRules.clientA), .elsewhere("10:50", "10:51"),
        ])
    }
  }

  @Test func aLockAtWhichTheAppHadAlreadyCrashedLastsUntilItsUnlock() {
    var day = SampleRules.day()
    day.appRuns = [DayBuilder.run(from: "09:00", alive: "10:00"), DayBuilder.run(from: "10:04", stopped: "18:00")]
    day.lock(from: "10:01", until: "10:10")
    day.busy(from: "10:05", until: "10:15")
    #expect(day.attention().rows == [.elsewhere("10:10", "10:15")])
  }

  @Test func aLockBeforeAnotherLockEndsWithItsOwnRunOfTheApp() {
    var day = SampleRules.day()
    day.appRuns = [DayBuilder.run(from: "09:00", alive: "10:03"), DayBuilder.run(from: "10:04", stopped: "18:00")]
    day.busy(from: "10:00", until: "10:40")
    day.lock(from: "10:01")
    day.lock(from: "10:20", until: "10:30")
    #expect(
      day.attention().rows == [
        .elsewhere("10:00", "10:01"), .elsewhere("10:04", "10:20"), .elsewhere("10:30", "10:40"),
      ])
  }

  @Test func anUnlockEndsEveryLockBeforeIt() {
    var day = SampleRules.day()
    day.busy(from: "10:00", until: "10:40")
    day.lock(from: "10:01")
    day.lock(from: "10:20", until: "10:30")
    #expect(day.attention().rows == [.elsewhere("10:00", "10:01"), .elsewhere("10:30", "10:40")])
  }

  @Test func aPauseLeavesTheAgentRunsAsTheyAre() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "10:00", until: "11:00")
    let runs = day.agentRuns()
    day.pause(from: "10:20", until: "10:40")
    #expect(day.agentRuns() == runs)
    #expect(runs.ranges(of: "ses-a") == [stretch("10:00", "11:00")])
  }

  @Test func aSleepEndsLikeItDoesForAgentRuns() {
    var day = SampleRules.day()
    day.agentRun("ses-a", from: "09:00", until: "12:00")
    day.sleep(from: "10:05")
    day.busy(from: "10:10", until: "10:20")
    day.sleep(from: "10:20", until: "10:25")
    day.busy(from: "10:22", until: "10:30")
    #expect(day.attention().rows == [.elsewhere("10:10", "10:20"), .elsewhere("10:25", "10:30")])
    #expect(day.agentRuns().ranges(of: "ses-a").dropFirst().first?.start == Moment("10:10").milliseconds)
  }

  @Test func aPinGivesTheClientUntilItEnds() {
    var day = SampleRules.day()
    day.pin("client-b", project: "app", at: "10:00", id: "pin")
    day.add(.pinEnded, from: .manual, at: "11:00")
    let segments = day.attention()
    let target = Target.client(clientID: "client-b", projectID: "app")
    #expect(segments.map(Row.init) == [Row("10:00", "11:00", .pin, nil, target)])
    #expect(segments.map(\.evidence) == [["pin"]])
  }

  @Test func aPinEndsWhenTheAppStopsAndStaysOffAfterTheRestart() {
    var day = SampleRules.day()
    day.appRuns = [DayBuilder.run(from: "09:00", alive: "10:30"), DayBuilder.run(from: "10:30", stopped: "18:00")]
    day.pin("client-b", at: "10:00")
    #expect(day.attention().rows == [Row("10:00", "10:30", .pin, nil, SampleRules.clientB)])
  }

  @Test func presentWithASessionInFrontIsAttentionOnItsClient() {
    var day = SampleRules.day()
    day.view("ses-a", at: "09:59:30", id: "view")
    day.input("10:00", "10:01")
    let segments = day.attention()
    #expect(segments.map(Row.init) == [Row("10:00", "10:01", .sessionInFront, "ses-a", SampleRules.clientA)])
    #expect(segments.map(\.evidence) == [["id-00003", "view"]])
  }

  /// A prompt under a pin starts a turn of the pinned client.
  @Test func theClientIsThatOfTheTurnAtThatMoment() {
    var day = SampleRules.day()
    day.inFront("ses-a", from: "10:00", until: "10:10")
    day.busy(from: "10:00", until: "10:10")
    day.pin("client-b", at: "10:05", id: "pin")
    day.prompt("ses-a", at: "10:05")
    day.add(.pinEnded, from: .manual, at: "10:06")
    let segments = day.attention()
    #expect(
      segments.rows == [
        Row("10:00", "10:05", .sessionInFront, "ses-a", SampleRules.clientA),
        Row("10:05", "10:06", .pin, nil, SampleRules.clientB),
        Row("10:06", "10:10", .sessionInFront, "ses-a", SampleRules.clientB),
      ])
    #expect(segments.filter { $0.reason == .sessionInFront }.map { $0.evidence.contains("pin") }.last == true)
  }

  @Test func anIgnoredTurnHasAttentionOfNoClient() {
    var day = SampleRules.day()
    day.inFront("ses-a", from: "10:00", until: "10:10")
    day.busy(from: "10:00", until: "10:10")
    day.correct("cor-1", to: nil, session: "ses-a", created: "20:00")
    let segments = day.attention()
    #expect(segments.rows == [Row("10:00", "10:10", .sessionInFront, "ses-a", .ignored)])
    #expect(segments.allSatisfy { $0.evidence.contains("cor-1") })
  }

  @Test func readingLastsForTheAllowanceOfTheResponse() {
    func reading(_ tokens: Int...) -> [Row] {
      var day = SampleRules.day()
      day.inFront("ses-a", from: "10:00", until: "10:30")
      day.input("10:00", "10:01")
      for (number, tokens) in tokens.enumerated() {
        day.response("ses-a", tokens: tokens, at: Moment(milliseconds: Moment("10:02").milliseconds + Int64(number)))
      }
      return day.attention(from: "10:01").rows
    }
    func row(until end: Moment) -> [Row] {
      [Row("10:02", end, .reading, "ses-a", SampleRules.clientA)]
    }
    #expect(reading(1000) == row(until: "10:04"))
    #expect(reading(3333) == row(until: Moment(milliseconds: Moment("10:01").milliseconds + 599_940)))
    #expect(reading(3334) == row(until: "10:11"))
    #expect(reading(1_000_000_000) == row(until: "10:11"))
    #expect(reading(333).isEmpty)
    #expect(reading(1000, 20) == row(until: "10:04"))
    #expect(reading(20, 1000).first?.range.end == Moment("10:04").milliseconds)
  }

  @Test func onlyAResponseOfTheSessionInFrontAfterTheLastInputIsRead() {
    var day = SampleRules.day()
    day.inFront("ses-a", from: "10:00", until: "10:30")
    day.input("10:00", "10:01")
    day.response("ses-a", tokens: 3000, at: "10:01")
    day.response("ses-b", tokens: 3000, at: "10:02")
    #expect(day.attention(from: "10:01").isEmpty)
  }

  @Test func atTheMacWithNoSessionInFrontIsElsewhere() {
    var day = SampleRules.day()
    day.input("10:00", "10:01")
    let segments = day.attention()
    #expect(segments.map(Row.init) == [.elsewhere("10:00", "10:01")])
    #expect(segments.map(\.evidence) == [["id-00002"]])
  }

  @Test func otherwiseThereIsNone() {
    var day = SampleRules.day()
    day.inFront("ses-a", from: "10:00", until: "10:30")
    #expect(day.attention().isEmpty)
    #expect(DayBuilder().attention().isEmpty)
  }
}
