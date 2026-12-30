import Synchronization
import Testing
import TrackerCore
import TrackerTestSupport

/// Random histories, with stops, faults and repeated imports in between, against a simple calculation of what must be
/// stored.
@Suite struct HistoryRandomTests {
  @Test(arguments: 0..<60 as Range<UInt64>)
  func anImportStoresExactlyWhatItsRulesSay(seed: UInt64) async throws {
    var history = RandomHistory(seed: seed)
    let bench = try HistoryBench()
    var certain: Set<String> = []
    var possible: [String: Observation] = [:]
    var records: [ImportRecord] = []
    for _ in 0..<history.integer(1...5) {
      if history.chance(40) { history.goOn() }
      let range = history.range()
      let expected = history.expected(range)
      for observation in expected where possible[observation.id] == nil { possible[observation.id] = observation }

      let stopAt = history.integer(1...20)
      let isStopping = history.chance(40)
      let isCall = history.chance(50)
      let steps = Counter()
      let stores = StoppingStores(bench: bench) { _ in
        if isStopping, !isCall, steps.next() == stopAt { throw Stop() }
      }
      let faulty = history.chance(30) ? "ses_\(history.integer(0...6))" : nil
      let faultyType = ["user", "synthetic", "idle"][history.integer(0...2)]
      let opencode = FakeOpencode(history.sessions, longestPage: history.integer(1...5)) { call, _ in
        if isStopping, isCall, steps.next() == stopAt { withUnsafeCurrentTask { $0?.cancel() } }
        return call.sessionID == faulty && call.type == faultyType ? FakeOpencode.failure : nil
      }

      let task = Task {
        try await bench.importer(opencode, observations: stores, imports: stores).run(range: range)
      }
      do {
        let summary = try await task.value
        let taken = Set(expected.compactMap(\.sessionID))
        let stored = taken.subtracting([faulty].compactMap(\.self))
        records.append(ImportRecord(range: range, sessionIDs: stored))
        certain.formUnion(expected.filter { stored.contains($0.sessionID ?? "") }.map(\.id))
        #expect(summary.sessionsStored == stored.count)
        #expect(summary.skipped == [.commandFailed: taken.count - stored.count, .unexpectedOutput: 0])
      } catch is Stop {
      } catch is CancellationError {
      }
      let imported = try bench.stored()
      #expect(certain.isSubset(of: imported.map(\.id)))
      for observation in imported { #expect(possible[observation.id] == observation) }
      let recorded = try bench.imports.imports()
      // A stop after the record is a finished import that could not tell.
      if recorded.count > records.count { records = recorded }
      #expect(recorded == records)
    }
  }

  /// When everything was recorded, an import changes no hours, wherever its range starts and ends.
  @Test(arguments: 0..<60 as Range<UInt64>, [false, true])
  func anImportOverRecordedTimeKeepsEveryPromptAndRun(seed: UInt64, withHiddenRuns: Bool) async throws {
    var work = RandomWork(seed: seed, withHiddenRuns: withHiddenRuns)
    let bench = try HistoryBench()
    try bench.record(work.recorded)
    try expectAllOf(work, in: bench)
    for _ in 0..<work.integer(1...4) {
      try await bench.run(FakeOpencode([work.opencode]), work.range())
      try expectAllOf(work, in: bench)
    }
  }

  @Test(arguments: 0..<60 as Range<UInt64>)
  func anImportOverAGapGivesWhatWasNotRecorded(seed: UInt64) async throws {
    var work = RandomWork(seed: seed)
    let bench = try HistoryBench()
    let gap = work.range()
    work.forget(gap)
    try bench.record(work.recorded)
    let margin = Int64(work.integer(0...120)) * 60_000 + RandomWork.largestDifference + 1
    try await bench.run(
      FakeOpencode([work.opencode]), TimeRange(start: gap.start - margin, end: gap.end + margin))
    try expectRuns(work, in: bench)
    for _ in 0..<work.integer(0...3) {
      try await bench.run(FakeOpencode([work.opencode]), work.range())
      try expectRuns(work, in: bench)
    }
  }

  private func expectAllOf(_ work: RandomWork, in bench: HistoryBench) throws {
    #expect(try bench.effective(RandomWork.session, .promptSent).map(\.at) == work.prompts.sorted())
    try expectRuns(work, in: bench)
  }

  /// A run lasts at least ten minutes, so none can be missing or be there twice.
  private func expectRuns(_ work: RandomWork, in bench: HistoryBench) throws {
    let found = try bench.agentTime(RandomWork.session)
    let time = { (ranges: [TimeRange]) in ranges.reduce(0) { $0 + $1.end - $1.start } }
    let atEveryEnd = 2 * RandomWork.largestDifference + 1
    #expect(abs(time(found) - time(work.runs)) <= Int64(2 * work.runs.count) * atEveryEnd)
    for run in work.runs {
      let covered = found.reduce(0) { $0 + max(0, min($1.end, run.end) - max($1.start, run.start)) }
      #expect(run.end - run.start - covered <= 2 * atEveryEnd)
    }
  }
}
