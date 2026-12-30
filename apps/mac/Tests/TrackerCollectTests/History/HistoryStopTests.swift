import Synchronization
import Testing
import TrackerCollect
import TrackerCore

/// An import can stop anywhere and be run again, and two never run at once.
@Suite(.timeLimit(.minutes(5))) struct HistoryStopTests {
  private static let sessions = (0..<4).map { number in
    let id = "ses_\(number)"
    return SampleSession(
      id: id, created: time(9), updated: time(16),
      messages: (0..<3).flatMap { turn in
        [
          SampleMessage(id: "msg_\(id)_\(turn)_a", type: "user", at: time(10 + Int64(turn))),
          SampleMessage(id: "msg_\(id)_\(turn)_b", type: "idle", at: time(10 + Int64(turn), 20)),
        ]
      })
  }

  private static func whole() async throws -> [Observation] {
    let bench = try HistoryBench()
    try await bench.run(FakeOpencode(sessions))
    return try bench.stored()
  }

  private static func expectCompleted(
    _ bench: HistoryBench, _ whole: [Observation], records: Int = 1, _ note: Comment
  ) async throws {
    let before = try bench.stored().count
    let summary = try await bench.run(FakeOpencode(sessions))
    #expect(try bench.stored() == whole, note)
    #expect(summary.observationsStored == whole.count - before, note)
    let record = ImportRecord(range: HistoryBench.range, sessionIDs: Set(sessions.map(\.id)))
    #expect(try bench.imports.imports() == Array(repeating: record, count: records), note)
  }

  /// Two calls for the list and five for each session.
  @Test(arguments: 1...22)
  func anImportCancelledAtAnyCallHasNoRecordAndIsCompletedByTheNext(stopAt: Int) async throws {
    let bench = try HistoryBench()
    let calls = Counter()
    let importer = Mutex<Task<ImportSummary, any Error>?>(nil)
    let opencode = FakeOpencode(Self.sessions) { _, _ in
      if calls.next() == stopAt { importer.withLock { $0?.cancel() } }
      return nil
    }
    let task = importer.withLock { importer in
      let started = Task { try await bench.run(opencode) }
      importer = started
      return started
    }
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(opencode.calls.count == stopAt)
    #expect(try bench.imports.imports().isEmpty)
    try await Self.expectCompleted(bench, try await Self.whole(), "stopped at call \(stopAt)")
  }

  @Test(arguments: StoppingStores.Moment.allCases, 1...4)
  func anImportStoppedAtAnyWriteIsCompletedByTheNext(moment: StoppingStores.Moment, stopAt: Int) async throws {
    let isRecord = moment == .beforeRecord || moment == .afterRecord
    guard stopAt == 1 || !isRecord else { return }
    let bench = try HistoryBench()
    let writes = Counter()
    let stores = StoppingStores(bench: bench) { if $0 == moment, writes.next() == stopAt { throw Stop() } }
    await #expect(throws: Stop.self) {
      try await bench.importer(FakeOpencode(Self.sessions), observations: stores, imports: stores)
        .run(range: HistoryBench.range)
    }
    let whole = try await Self.whole()
    for session in Self.sessions.map(\.id) {
      let stored = try bench.stored(session)
      #expect(stored.isEmpty || stored == whole.filter { $0.sessionID == session }, "half of \(session) is stored")
    }
    let isRecorded = moment == .afterRecord
    #expect(try bench.imports.imports().count == (isRecorded ? 1 : 0))
    try await Self.expectCompleted(
      bench, whole, records: isRecorded ? 2 : 1, "stopped \(moment) \(stopAt)")
  }

  @Test func aStoppedImportDropsNoLiveFact() async throws {
    let bench = try HistoryBench()
    try bench.record(Live.prompt("msg_live", "ses_0", time(10, 5)))
    let stores = StoppingStores(bench: bench) { if $0 == .beforeRecord { throw Stop() } }
    _ = try? await bench.importer(FakeOpencode(Self.sessions), observations: stores, imports: stores)
      .run(range: HistoryBench.range)
    #expect(try bench.effective().contains { $0.source == .server })
  }

  /// The fake reports two calls at once.
  @Test func twoImportsRunOneAfterTheOther() async throws {
    let bench = try HistoryBench()
    let opencode = FakeOpencode(Self.sessions) { _, _ in
      try await Task.sleep(for: .milliseconds(1))
      return nil
    }
    let importer = bench.importer(opencode)
    async let one = importer.run(range: HistoryBench.range)
    async let other = importer.run(range: HistoryBench.range)
    let summaries = try await [one, other]
    let whole = try await Self.whole()
    #expect(try bench.stored() == whole)
    #expect(Set(summaries.map(\.observationsStored)) == [0, whole.count])
    let half = opencode.calls.count / 2
    #expect(Array(opencode.calls.prefix(half)) == Array(opencode.calls.suffix(half)))
  }

  @Test func anImportAfterAFailedOneStillRuns() async throws {
    let bench = try HistoryBench()
    let calls = Counter()
    let importer = bench.importer(
      FakeOpencode(Self.sessions) { _, _ in calls.next() == 1 ? FakeOpencode.failure : nil })
    async let failed = importer.run(range: HistoryBench.range)
    _ = try? await failed
    #expect(try await importer.run(range: HistoryBench.range).sessionsStored == 4)
  }

  /// The one that waits is given up without a call, and the running one goes on.
  @Test func cancellingAWaitingImportLeavesTheRunningOneAlone() async throws {
    let bench = try HistoryBench()
    let (started, start) = AsyncStream.makeStream(of: Void.self)
    let (released, release) = AsyncStream.makeStream(of: Void.self)
    let calls = Counter()
    let opencode = FakeOpencode(Self.sessions) { _, _ in
      if calls.next() == 1 {
        start.finish()
        for await _ in released {}
      }
      return nil
    }
    let importer = bench.importer(opencode)
    let running = Task { try await importer.run(range: HistoryBench.range) }
    for await _ in started {}
    let waiting = Task { try await importer.run(range: HistoryBench.range) }
    waiting.cancel()
    release.finish()
    #expect(try await running.value.sessionsStored == 4)
    await #expect(throws: CancellationError.self) { try await waiting.value }
    #expect(opencode.calls.count == 22)
  }
}
