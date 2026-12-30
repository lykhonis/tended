import Testing
import TrackerCore

/// Recorded runs that the messages do not show, or do not show the end of.
@Suite struct HistoryKeptRunTests {
  struct Case: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let recorded: [Observation]
    let messages: [SampleMessage]
    let minutes: Int64
  }

  private static let died = Case(
    testDescription: "opencode died in a run, and the session went on after the range",
    recorded: Live.runWithoutEnd("a", "ses_a", from: time(16), lastSign: time(16, 29))
      + Live.run("b", "ses_a", from: time(19, 50), to: time(20)),
    messages: [message("user", time(16)), message("user", time(19, 50)), message("idle", time(20))], minutes: 39)
  private static let diedTwice = Case(
    testDescription: "opencode died twice inside the range",
    recorded: Live.runWithoutEnd("a", "ses_a", from: time(16), lastSign: time(16, 5))
      + Live.runWithoutEnd("b", "ses_a", from: time(16, 40), lastSign: time(16, 50)),
    messages: [message("user", time(16)), message("user", time(16, 40))], minutes: 15)
  private static let diedAndWentOn = Case(
    testDescription: "opencode died, and the session went on inside the range",
    recorded: diedAtTen + Live.run("b", "ses_a", from: time(12), to: time(12, 10)),
    messages: [message("user", time(10)), message("user", time(12)), message("idle", time(12, 10))], minutes: 15)
  private static let startedBySkill = Case(
    testDescription: "a run that a skill started", recorded: twoRuns,
    messages: [message("user", time(10)), message("idle", time(10, 30)), message("idle", time(12, 20))], minutes: 50)
  private static let reverted = Case(
    testDescription: "a run whose messages were reverted", recorded: twoRuns,
    messages: [message("user", time(10)), message("idle", time(10, 30))], minutes: 50)

  private static let revertedAfterDeath = Case(
    testDescription: "opencode died, and the messages of the run after it were reverted",
    recorded: diedAtTen + Live.run("b", "ses_a", from: time(12), to: time(12, 20)),
    messages: [message("user", time(10))], minutes: 25)
  private static let twoRevertedAfterDeath = Case(
    testDescription: "opencode died, and the messages of two runs after it were reverted",
    recorded: revertedAfterDeath.recorded + Live.run("c", "ses_a", from: time(14), to: time(14, 20)),
    messages: [message("user", time(10))], minutes: 45)
  private static let withoutIdle = Case(
    testDescription: "a whole run whose end the messages do not show",
    recorded: Live.run("a", "ses_a", from: time(12), to: time(12, 20)),
    messages: [message("user", time(12))], minutes: 20)

  private static let endedAndWentOn = Case(
    testDescription: "two whole runs that the messages show as one",
    recorded: withoutIdle.recorded + Live.run("d", "ses_a", from: time(13), to: time(13, 10)),
    messages: withoutIdle.messages + [message("user", time(13)), message("idle", time(13, 10))], minutes: 30)
  private static let revertedAndWentOn = Case(
    testDescription: "opencode died, the run after it was reverted, and the session went on",
    recorded: revertedAfterDeath.recorded + Live.run("d", "ses_a", from: time(13), to: time(13, 10)),
    messages: revertedAfterDeath.messages + [message("user", time(13)), message("idle", time(13, 10))], minutes: 35)

  private static let cases = [
    died, diedTwice, diedAndWentOn, startedBySkill, reverted, revertedAfterDeath, twoRevertedAfterDeath, withoutIdle,
    endedAndWentOn, revertedAndWentOn,
  ]
  private static let diedAtTen = Live.runWithoutEnd("a", "ses_a", from: time(10), lastSign: time(10, 5))
  private static let twoRuns =
    Live.run("a", "ses_a", from: time(10), to: time(10, 30)) + Live.run("b", "ses_a", from: time(12), to: time(12, 20))

  private let bench: HistoryBench

  init() throws {
    bench = try HistoryBench()
  }

  private static func message(_ type: String, _ at: Int64) -> SampleMessage {
    SampleMessage(id: "msg_\(at)", type: type, at: at)
  }

  private static func opencode(_ messages: [SampleMessage]) -> FakeOpencode {
    FakeOpencode([SampleSession(id: "ses_a", created: time(1), updated: time(23), messages: messages)])
  }

  private static func minutes(_ bench: HistoryBench) throws -> Int64 {
    try bench.agentTime("ses_a").reduce(0) { $0 + $1.end - $1.start } / 60_000
  }

  // MARK: The time of a run

  @Test(arguments: cases)
  func anImportKeepsTheRecordedMinutes(of sample: Case) async throws {
    try bench.record(sample.recorded)
    let before = try Self.minutes(bench)
    #expect(before == sample.minutes)
    try await bench.run(Self.opencode(sample.messages))
    let after = try Self.minutes(bench)
    #expect(after == sample.minutes)
  }

  // MARK: At the ends of the range

  @Test(arguments: [(time(8, 50), time(9, 10)), (time(16, 50), time(17, 10))])
  func aRunWithoutMessagesAcrossAnEndOfTheRangeKeepsItsLength(start: Int64, end: Int64) async throws {
    try bench.record(Live.run("a", "ses_a", from: start, to: end))
    try await bench.run(Self.opencode([]))
    #expect(try bench.agentTime("ses_a") == [TimeRange(start: start, end: end)])
  }

  @Test func aRunWithoutMessagesThatOpencodeDiedInEndsAtItsLastSignOfLife() async throws {
    try bench.record(Live.runWithoutEnd("a", "ses_a", from: time(12), lastSign: time(12, 15)))
    try await bench.run(Self.opencode([]))
    #expect(try bench.agentTime("ses_a") == [TimeRange(start: time(12), end: time(12, 15))])
  }

  @Test(arguments: [[], [message("user", time(16, 50))]])
  func aRunThatIsGoingOnKeepsWhatIsRecordedLater(messages: [SampleMessage]) async throws {
    let run = Live.run("a", "ses_a", from: time(16, 50), to: time(17, 10))
    try bench.record(run.filter { $0.at < time(17) })
    try await bench.run(Self.opencode(messages), now: time(17))
    #expect(try bench.agentTime("ses_a") == [TimeRange(start: time(16, 50), end: time(16, 59))])
    try bench.record(run.filter { $0.at >= time(17) })
    #expect(try bench.agentTime("ses_a") == [TimeRange(start: time(16, 50), end: time(17, 10))])
    try await bench.run(Self.opencode(messages))
    #expect(try bench.agentTime("ses_a") == [TimeRange(start: time(16, 50), end: time(17, 10))])
  }

  @Test(arguments: [(time(8, 50), time(9, 10)), (time(16, 50), time(17, 10))])
  func aRunThatOpencodeDiedInAcrossAnEndOfTheRangeKeepsItsLength(start: Int64, lastSign: Int64) async throws {
    try bench.record(Live.runWithoutEnd("a", "ses_a", from: start, lastSign: lastSign))
    try await bench.run(Self.opencode([Self.message("user", start)]))
    #expect(try bench.agentTime("ses_a") == [TimeRange(start: start, end: lastSign)])
  }

  @Test func aStartAfterADeathThatBeganBeforeTheRangeIsKept() async throws {
    try bench.record(
      Live.runWithoutEnd("a", "ses_a", from: time(8, 30), lastSign: time(9, 9))
        + Live.run("b", "ses_a", from: time(9, 15), to: time(10)))
    try await bench.run(Self.opencode([Self.message("user", time(8, 30)), Self.message("idle", time(10))]))
    #expect(
      try bench.agentTime("ses_a") == [
        TimeRange(start: time(8, 30), end: time(9, 9)), TimeRange(start: time(9, 15), end: time(10)),
      ])
  }

  /// Nothing was recorded between 10:00 and 12:20, so the two runs of the messages were recorded as one.
  @Test func aRecordedEndAfterAGapEndsTheLastRunOfTheMessages() async throws {
    let recorded = Live.run("a", "ses_a", from: time(10), to: time(12, 20))
    try bench.record(recorded.filter { $0.data != .runAlive })
    try await bench.run(
      Self.opencode([
        Self.message("user", time(10)), Self.message("idle", time(10, 30)), Self.message("user", time(12)),
      ]))
    #expect(
      try bench.agentTime("ses_a") == [
        TimeRange(start: time(10), end: time(10, 30)), TimeRange(start: time(12), end: time(12, 20)),
      ])
  }

  // MARK: Nothing more is kept

  @Test func aRunThatTouchesARunOfTheMessagesIsNotKept() async throws {
    let second = Live.run("b", "ses_a", from: time(10, 30), to: time(10, 50))
    try bench.record(Live.run("a", "ses_a", from: time(10), to: time(10, 30)) + second)
    try await bench.run(Self.opencode([Self.message("user", time(10)), Self.message("idle", time(10, 30))]))
    #expect(try bench.agentTime("ses_a") == [TimeRange(start: time(10), end: time(10, 30))])
    let imported = try bench.stored("ses_a").filter { $0.source == .historyImport }
    #expect(!imported.contains { fact in second.contains { fact.id.contains($0.id) } })
  }

  // MARK: Importing again

  @Test(arguments: cases)
  func theSameImportAgainStoresNothing(of sample: Case) async throws {
    try bench.record(sample.recorded)
    try await bench.run(Self.opencode(sample.messages))
    let stored = try bench.stored()
    #expect(try await bench.run(Self.opencode(sample.messages)).observationsStored == 0)
    #expect(try bench.stored() == stored)
    #expect(try Self.minutes(bench) == sample.minutes)
  }

  @Test(arguments: cases)
  func anImportInTwoPartsGivesTheSameMinutes(of sample: Case) async throws {
    let range = HistoryBench.range
    for between in stride(from: time(9, 10), through: time(16, 50), by: 10 * 60_000) {
      let parts = [TimeRange(start: range.start, end: between), TimeRange(start: between, end: range.end)]
      for order in [parts, parts.reversed()] {
        let bench = try HistoryBench()
        try bench.record(sample.recorded)
        for part in order { try await bench.run(Self.opencode(sample.messages), part) }
        #expect(try Self.minutes(bench) == sample.minutes, "\(order)")
      }
    }
  }

  /// The first import comes at 12:30, before the last run.
  @Test(arguments: [endedAndWentOn, revertedAndWentOn])
  func anImportBeforeTheSessionWentOnChangesNothingLater(of sample: Case) async throws {
    let first = TimeRange(start: HistoryBench.range.start, end: time(12, 30))
    try bench.record(sample.recorded.filter { $0.at < first.end })
    try await bench.run(Self.opencode(sample.messages.filter { $0.at < first.end }), now: first.end)
    try bench.record(sample.recorded.filter { $0.at >= first.end })
    #expect(try Self.minutes(bench) == sample.minutes)
    try await bench.run(Self.opencode(sample.messages))
    #expect(try Self.minutes(bench) == sample.minutes)
  }

  @Test func twoRunsMillisecondsApartLoseNothing() async throws {
    let recorded =
      Live.run("a", "ses_a", from: time(12), to: time(12, 20))
      + Live.run("b", "ses_a", from: time(12, 20, 0, 5), to: time(12, 40))
    try bench.record(recorded)
    let before = try bench.agentTime("ses_a")
    try await bench.run(Self.opencode([Self.message("user", time(12)), Self.message("idle", time(12, 40))]))
    #expect(try bench.agentTime("ses_a") == before)
  }

  @Test func aKeptRunWhoseMessagesComeBackCountsOnce() async throws {
    try bench.record(Self.reverted.recorded)
    try await bench.run(Self.opencode(Self.reverted.messages))
    #expect(try Self.minutes(bench) == Self.reverted.minutes)
    let messages = Self.reverted.messages + [Self.message("user", time(12)), Self.message("idle", time(12, 20))]
    try await bench.run(Self.opencode(messages))
    #expect(
      try bench.agentTime("ses_a") == [
        TimeRange(start: time(10), end: time(10, 30)), TimeRange(start: time(12), end: time(12, 20)),
      ])
  }
}
