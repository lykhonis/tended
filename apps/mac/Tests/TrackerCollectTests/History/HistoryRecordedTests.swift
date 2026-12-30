import Testing
import TrackerCore

/// What the plugin recorded of the same prompts and runs. The times of opencode's messages can differ from the recorded
/// ones, so at an end of the range one of the two can lie inside and the other outside.
@Suite struct HistoryRecordedTests {
  private static let ends = [HistoryBench.range.start, HistoryBench.range.end]
  /// The first import covers the range, the others the time before and after it.
  private static let orders = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [2, 1, 0]]
  private static let ranges = [
    HistoryBench.range, TimeRange(start: time(0), end: HistoryBench.range.start),
    TimeRange(start: HistoryBench.range.end, end: time(24)),
  ]

  private let bench: HistoryBench

  init() throws {
    bench = try HistoryBench()
  }

  private func session(_ messages: [SampleMessage]) -> SampleSession {
    SampleSession(id: "ses_a", created: time(1), updated: time(23), messages: messages)
  }

  private func prompts() throws -> [Int64] { try bench.effective("ses_a", .promptSent).map(\.at) }

  /// A prompt that waits until the agent is done can become a message much later than it was sent.
  @Test(arguments: ends, [(-1, 1), (-1, 0), (0, -1), (-1_200_000, 600_000), (5, 9), (-9, -5)] as [(Int64, Int64)])
  func aPromptAtAnEndOfTheRangeCountsOnceAndWhenItWasSent(end: Int64, offsets: (sent: Int64, message: Int64))
    async throws
  {
    for order in Self.orders {
      let bench = try HistoryBench()
      try bench.record(Live.prompt("msg_a", "ses_a", end + offsets.sent, automation: true))
      let opencode = FakeOpencode([
        session([SampleMessage(id: "msg_a", type: "user", at: end + offsets.message, isAutomation: true)])
      ])
      for index in order {
        try await bench.run(opencode, Self.ranges[index])
        let prompts = try bench.effective("ses_a", .promptSent)
        #expect(prompts.map(\.at) == [end + offsets.sent], "\(order) after \(index)")
        #expect(prompts.map(\.data) == [.promptSent(messageID: "msg_a", automation: true)])
      }
    }
  }

  @Test func aPromptThatIsNoMessageYetIsNotLost() async throws {
    let running = [SampleMessage(id: "msg_a", type: "user", at: time(16))]
    try bench.record(Live.prompt("msg_a", "ses_a", time(16)), Live.prompt("msg_b", "ses_a", time(16, 50)))
    try await bench.run(FakeOpencode([session(running)]))
    #expect(try prompts() == [time(16), time(16, 50)])

    let delivered = running + [SampleMessage(id: "msg_b", type: "user", at: time(17, 30))]
    try await bench.run(FakeOpencode([session(delivered)]), TimeRange(start: time(17), end: time(18)))
    #expect(try prompts() == [time(16), time(16, 50)])
  }

  /// It was sent in the range of the first import and became a message in that of the second.
  @Test func aPromptRecordedAfterTheImportOfItsTimeIsNotLost() async throws {
    let opencode = FakeOpencode([session([SampleMessage(id: "msg_a", type: "user", at: time(17, 30))])])
    try await bench.run(opencode)
    try bench.record(Live.prompt("msg_a", "ses_a", time(16, 50)))
    #expect(try prompts().isEmpty)
    try await bench.run(opencode, TimeRange(start: time(17), end: time(18)))
    #expect(try prompts() == [time(17, 30)])
  }

  @Test func whatTheImportGivesReplacesWhatWasRecorded() async throws {
    try bench.record(
      [Live.prompt("msg_a", "ses_a", time(10))] + Live.run("a", "ses_a", from: time(10), to: time(10, 30)))
    try await bench.run(
      FakeOpencode([
        session([
          SampleMessage(id: "msg_a", type: "user", at: time(10)),
          SampleMessage(id: "msg_b", type: "idle", at: time(10, 30)),
        ])
      ]))
    #expect(
      try bench.effective("ses_a").map(\.id)
        == ["imp-msg_a-prompt.sent", "imp-msg_a-run.started", "imp-msg_b-run.ended", "imp-ses_a-seen-\(time(23))"])
    #expect(try bench.agentTime("ses_a") == [TimeRange(start: time(10), end: time(10, 30))])
  }

  enum Part: CaseIterable, Sendable { case start, end }

  /// A run of 40 minutes starts or ends at an end of the range, and is shown a little earlier or later than recorded.
  /// Runs before and after it must stay as they are, too.
  @Test(arguments: ends, Part.allCases)
  func aRunAtAnEndOfTheRangeKeepsItsLength(end: Int64, part: Part) async throws {
    for (recorded, shown) in [(-1, 0), (0, -1), (-3000, 4000), (4000, -3000), (0, 0), (-5, -2), (2, 5)]
      as [(Int64, Int64)]
    {
      for order in Self.orders {
        let bench = try HistoryBench()
        let length: Int64 = 40 * 60_000
        let start = part == .start ? end : end - length
        var live: [Observation] = []
        var messages: [SampleMessage] = []
        for (number, begin) in [start - 3 * length, start, start + 3 * length].enumerated() {
          let ends = [begin, begin + length]
          live += Live.run("\(number)", "ses_a", from: ends[0] + recorded, to: ends[1] + recorded)
          messages.append(SampleMessage(id: "msg_\(number)_a", type: "user", at: ends[0] + shown))
          messages.append(SampleMessage(id: "msg_\(number)_b", type: "idle", at: ends[1] + shown))
        }
        try bench.record(live)
        for index in order {
          try await bench.run(FakeOpencode([session(messages)]), Self.ranges[index])
          let runs = try bench.agentTime("ses_a").filter { $0.end - $0.start > 10_000 }
          let note: Comment = "recorded \(recorded), shown \(shown), \(order) after \(index)"
          #expect(runs.count == 3, note)
          #expect(runs.allSatisfy { abs($0.end - $0.start - length) <= 7000 }, note)
        }
      }
    }
  }

  /// Without the end it would last until the last sign of life before the range.
  @Test func aRunStillGoingOnAtTheEndOfTheRangeKeepsItsRecordedEnd() async throws {
    try bench.record(Live.run("a", "ses_a", from: time(16), to: time(17, 45)))
    try await bench.run(
      FakeOpencode([
        session([
          SampleMessage(id: "msg_a", type: "user", at: time(16)),
          SampleMessage(id: "msg_b", type: "idle", at: time(17, 45)),
        ])
      ]))
    #expect(try bench.agentTime("ses_a") == [TimeRange(start: time(16), end: time(17, 45))])
  }

  /// opencode stopped at 8:30 and went on with the run at 9:30, which no message shows.
  @Test func aRunTakenUpAgainInTheRangeKeepsItsRecordedStart() async throws {
    let first = Live.run("a", "ses_a", from: time(8), to: time(8, 30)).dropLast()
    try bench.record(first + Live.run("b", "ses_a", from: time(9, 30), to: time(10)))
    let messages = [
      SampleMessage(id: "msg_a", type: "user", at: time(8)), SampleMessage(id: "msg_b", type: "idle", at: time(10)),
    ]
    try await bench.run(FakeOpencode([session(messages)]))
    #expect(
      try bench.agentTime("ses_a") == [
        TimeRange(start: time(8), end: time(8, 29)), TimeRange(start: time(9, 30), end: time(10)),
      ])
  }

  /// Two whole runs were recorded, five minutes apart inside the range, and one of them goes past an end of it. The
  /// messages show one run, and taking over only one side of the interruption would lose most of it.
  @Test(arguments: [(time(8, 30), time(10)), (time(16), time(17, 30))])
  func aRunInterruptedNearAnEndOfTheRangeIsNotCutShort(start: Int64, end: Int64) async throws {
    let stop = start + 40 * 60_000
    try bench.record(
      Live.run("a", "ses_a", from: start, to: stop) + Live.run("b", "ses_a", from: stop + 5 * 60_000, to: end))
    let messages = [
      SampleMessage(id: "msg_a", type: "user", at: start), SampleMessage(id: "msg_b", type: "idle", at: end),
    ]
    try await bench.run(FakeOpencode([session(messages)]))
    #expect(
      try bench.agentTime("ses_a") == [
        TimeRange(start: start, end: stop), TimeRange(start: stop + 5 * 60_000, end: end),
      ])
  }

  /// The plugin recorded nothing from 10:00 to 13:00.
  @Test func aRepairFillsAGapAndLeavesTheRestAsItIs() async throws {
    let runs: [(Int64, Int64)] = [(8, 30), (9, 40), (10, 20), (11, 10), (12, 50), (13, 5), (14, 30)]
    var messages: [SampleMessage] = []
    for (hour, minutes) in runs {
      messages.append(SampleMessage(id: "msg_\(hour)_a", type: "user", at: time(hour)))
      messages.append(SampleMessage(id: "msg_\(hour)_b", type: "idle", at: time(hour, minutes)))
      if !(10..<13).contains(hour) {
        try bench.record(Live.prompt("msg_\(hour)_a", "ses_a", time(hour)))
        try bench.record(Live.run("\(hour)", "ses_a", from: time(hour), to: time(hour, minutes)))
      }
    }
    try await bench.run(FakeOpencode([session(messages)]), TimeRange(start: time(9, 50), end: time(12, 55)))
    #expect(
      try bench.agentTime("ses_a") == runs.map { TimeRange(start: time($0.0), end: time($0.0, $0.1)) })
    #expect(try prompts() == runs.map { time($0.0) })
  }
}
