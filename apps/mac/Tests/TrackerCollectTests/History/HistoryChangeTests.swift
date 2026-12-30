import Synchronization
import Testing
import TrackerCore

/// opencode goes on working while an import reads, and its times need not be in order.
@Suite struct HistoryChangeTests {
  private static func sessions(_ count: Int) -> [SampleSession] {
    (0..<count).map { number in
      SampleSession(
        id: "ses_\(number)", created: time(9), updated: time(10, 0, Int64(number)),
        messages: [SampleMessage(id: "msg_\(number)", type: "user", at: time(9))])
    }
  }

  /// A session that is updated between two pages changes its place in the list.
  @Test(arguments: [0, 5, 9, 10, 11, 15, 19, 20, 24], 1...2)
  func aSessionUpdatedBetweenTwoPagesIsTaken(number: Int, page: Int) async throws {
    let bench = try HistoryBench()
    let pages = Counter()
    let opencode = FakeOpencode(Self.sessions(25), longestPage: 10) { call, opencode in
      if call.isSessionList, pages.next() == page + 1 {
        opencode.change("ses_\(number)") {
          $0.updated = time(29)
          $0.title = "New title"
        }
      }
      return nil
    }
    let summary = try await bench.run(opencode)
    #expect(summary.sessionsStored == 25)
    #expect(try bench.stored(nil, .promptSent).count == 25)
    #expect(try bench.stored(nil, .sessionSeen).count == 25)
    #expect(try bench.stored("ses_\(number)", .sessionSeen).map(\.at) == [time(29)])
  }

  @Test func aSessionCreatedOrDeletedWhileTheListIsReadHidesNoOther() async throws {
    let bench = try HistoryBench()
    let pages = Counter()
    let opencode = FakeOpencode(Self.sessions(25), longestPage: 10) { call, opencode in
      guard call.isSessionList, pages.next() == 2 else { return nil }
      opencode.remove("ses_3")
      opencode.remove("ses_9")
      opencode.remove("ses_15")
      opencode.add(SampleSession(id: "ses_new", created: time(30), updated: time(30)))
      return nil
    }
    let summary = try await bench.run(opencode)
    // The two that were listed before they were deleted have no messages to read any more.
    #expect(summary.skipped == [.commandFailed: 2, .unexpectedOutput: 0])
    #expect(summary.sessionsStored == 22)
  }

  /// Everything that comes after the start of the import lies after what it covers.
  @Test(arguments: ["user", "synthetic", "idle"])
  func aSessionThatGoesOnWhileItIsReadLosesNothing(type: String) async throws {
    let bench = try HistoryBench()
    let start = time(12)
    let now = Mutex(start)
    let messages = [
      SampleMessage(id: "msg_1", type: "user", at: time(11)),
      SampleMessage(id: "msg_2", type: "idle", at: time(11, 30)),
      SampleMessage(id: "msg_3", type: "user", at: time(11, 50)),
    ]
    let session = SampleSession(id: "ses_a", created: time(9), updated: time(11, 55), messages: messages)
    try bench.record(Live.run("a", "ses_a", from: time(11), to: time(11, 30)))
    let opencode = FakeOpencode([session]) { call, opencode in
      guard call.type == type, now.withLock({ $0 }) == start else { return nil }
      now.withLock { $0 = time(12, 3) }
      opencode.change("ses_a") { session in
        session.messages += [
          SampleMessage(id: "msg_4", type: "idle", at: time(12, 1)),
          SampleMessage(id: "msg_5", type: "user", at: time(12, 2)),
        ]
        session.updated = time(12, 2)
      }
      return nil
    }
    let importer = bench.importer(opencode) { now.withLock { $0 } }
    #expect(try await importer.run(range: TimeRange(start: 0, end: time(24))).range.end == start)
    #expect(try bench.stored("ses_a", .promptSent).map(\.at) == [time(11), time(11, 50)])
    #expect(try bench.stored("ses_a", .runEnded).filter { $0.source == .historyImport }.map(\.at) == [time(11, 30)])
    #expect(try bench.stored("ses_a", .runStarted).last?.at == time(11, 50))

    // The plugin records what comes after, and the next import adds nothing to it but what it covers itself.
    try bench.record(
      Live.fact("alive", .runAlive, "ses_a", time(12)),
      Live.fact("end", .runEnded(outcome: .succeeded), "ses_a", time(12, 1)),
      Live.fact("next", .runStarted, "ses_a", time(12, 2)), Live.prompt("msg_5", "ses_a", time(12, 2)),
      Live.fact("last", .runEnded(outcome: .succeeded), "ses_a", time(12, 20)))
    let hours = [
      TimeRange(start: time(11), end: time(11, 30)), TimeRange(start: time(11, 50), end: time(12, 1)),
      TimeRange(start: time(12, 2), end: time(12, 20)),
    ]
    #expect(try bench.agentTime("ses_a") == hours)
    opencode.change("ses_a") { session in
      session.messages.append(SampleMessage(id: "msg_6", type: "idle", at: time(12, 20)))
      session.updated = time(12, 20)
    }
    try await bench.run(opencode, TimeRange(start: 0, end: time(24)))
    #expect(try bench.agentTime("ses_a") == hours)
    #expect(try bench.effective("ses_a", .promptSent).count == 3)
  }

  @Test func messagesInAnyOrderAreReadInTheOrderOfTheirTimes() async throws {
    let messages = [
      SampleMessage(id: "msg_1", type: "idle", at: time(10, 30)),
      SampleMessage(id: "msg_2", type: "user", at: time(10)),
      SampleMessage(id: "msg_3", type: "synthetic", at: time(10, 10)),
      // In one millisecond, by their identifiers: the run ends and the next one starts.
      SampleMessage(id: "msg_4", type: "idle", at: time(11)), SampleMessage(id: "msg_5", type: "user", at: time(11)),
      SampleMessage(id: "msg_0", type: "synthetic", at: time(10, 40)),
      SampleMessage(id: "msg_6", type: "idle", at: time(11, 10)),
    ]
    let bench = try HistoryBench()
    try await bench.run(
      FakeOpencode([SampleSession(id: "ses_a", created: time(9), updated: time(12), messages: messages)]))
    #expect(
      try bench.agentTime("ses_a") == [
        TimeRange(start: time(10), end: time(10, 30)), TimeRange(start: time(10, 40), end: time(11, 10)),
      ])
    #expect(try bench.stored("ses_a", .runStarted).map(\.at) == [time(10), time(10, 40), time(11)])
  }

  /// The clock went back: the last update lies before the open run.
  @Test func aLastUpdateBeforeTheOpenRunIsNoSignOfItsLife() async throws {
    let bench = try HistoryBench()
    let messages = [
      SampleMessage(id: "msg_1", type: "user", at: time(10)),
      SampleMessage(id: "msg_2", type: "idle", at: time(10, 10)),
      SampleMessage(id: "msg_3", type: "user", at: time(12)),
    ]
    try await bench.run(
      FakeOpencode([SampleSession(id: "ses_a", created: time(13), updated: time(11), messages: messages)]))
    #expect(try bench.stored("ses_a", .runAlive).isEmpty)
    #expect(try bench.stored("ses_a", .promptSent).count == 2)
  }

  /// Its next update is a new identifier, so the run grows with every import until it ends.
  @Test func anOpenRunGrowsWithEachImport() async throws {
    let bench = try HistoryBench()
    var session = SampleSession(
      id: "ses_a", created: time(9), updated: time(10, 10),
      messages: [SampleMessage(id: "msg_1", type: "user", at: time(10))])
    for minutes in [10, 10, 30] as [Int64] {
      session.updated = time(10, minutes)
      try await bench.run(FakeOpencode([session]))
      #expect(try bench.agentTime("ses_a") == [TimeRange(start: time(10), end: time(10, minutes))])
    }
    session.messages.append(SampleMessage(id: "msg_2", type: "idle", at: time(10, 40)))
    session.updated = time(11)
    try await bench.run(FakeOpencode([session]))
    #expect(try bench.agentTime("ses_a") == [TimeRange(start: time(10), end: time(10, 40))])
  }
}
