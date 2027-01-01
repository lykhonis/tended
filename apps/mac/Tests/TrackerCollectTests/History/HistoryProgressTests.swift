import Foundation
import Testing
import TrackerCollect
import TrackerCore

/// An import tells its progress, to every listener, and goes on without its caller.
@Suite(.timeLimit(.minutes(2))) struct HistoryProgressTests {
  static func sessions(_ count: Int, untitled: Int? = nil) -> [SampleSession] {
    (1...count).map { number in
      SampleSession(
        id: String(format: "ses_%03d", number), title: number == untitled ? nil : "Sample title \(number)",
        created: time(9) + Int64(number) * 1000, updated: time(16),
        messages: [
          SampleMessage(id: "msg_\(number)_a", type: "user", at: time(10)),
          SampleMessage(id: "msg_\(number)_b", type: "idle", at: time(10, 20)),
        ])
    }
  }

  private static let three = sessions(3)

  /// What the importer gives for the same history when nothing is watched.
  private static func summary(of sessions: [SampleSession]) async throws -> ImportSummary {
    try await HistoryBench().run(FakeOpencode(sessions))
  }

  /// Takes the update before each step from every listener, and only then releases the step.
  private static func drive(_ held: HeldImport, _ listeners: inout [Updates]) async -> [[ImportProgress]] {
    var taken = Array(repeating: [ImportProgress](), count: listeners.count)
    for step in 0..<5 {
      for index in listeners.indices {
        if let update = await listeners[index].next() { taken[index].append(update) }
      }
      if step < 4 { await held.release() } else { held.releaseRecord() }
    }
    for index in listeners.indices {
      if let update = await listeners[index].next() { taken[index].append(update) }
    }
    return taken
  }

  @Test func beforeAnImportThereIsNoProgress() async throws {
    let held = try HeldImport(Self.three)
    var updates = await Updates(of: held.importer)
    #expect(await held.importer.progress == nil)
    #expect(await updates.next() == nil)
  }

  @Test func anImportGivesEachPhaseAndEachSessionInOrder() async throws {
    let held = try HeldImport(Self.three)
    var listeners = [await Updates(of: held.importer)]
    #expect(await listeners[0].next() == nil)
    #expect(await held.importer.start(range: HistoryBench.range))

    let steps = await Self.drive(held, &listeners)[0]

    let expected = try await Self.summary(of: Self.three)
    #expect(
      steps.map(\.phase) == [.listing, .reading, .reading, .reading, .reading, .finished(expected, at: time(30))])
    #expect(steps.map(\.sessionsTotal) == [nil, 3, 3, 3, 3, 3])
    #expect(steps.map(\.sessionsDone) == [0, 0, 1, 2, 3, 3])
    #expect(steps.allSatisfy { $0.range == HistoryBench.range })
    #expect(await held.importer.progress == steps.last)
  }

  @Test func theEndStaysUntilANewImportReplacesIt() async throws {
    let held = try HeldImport(Self.three)
    await held.releaseAll()
    var updates = await Updates(of: held.importer)
    _ = await updates.next()
    #expect(await held.importer.start(range: HistoryBench.range))
    let first = await updates.untilEnd()
    #expect(await held.importer.progress == first)

    held.clock.set(time(31))
    #expect(await held.importer.start(range: HistoryBench.range))
    let second = await updates.untilEnd()
    #expect(await held.importer.progress == second)
    #expect(first != second)
    guard case .finished(_, let at)? = second?.phase else {
      Issue.record("not finished: \(String(describing: second))")
      return
    }
    #expect(at == time(31))
  }

  @Test func aStreamTakenHalfwayStartsWithThePresentProgress() async throws {
    let held = try HeldImport(Self.three)
    var early = await Updates(of: held.importer)
    _ = await early.next()
    #expect(await held.importer.start(range: HistoryBench.range))
    for _ in 0..<2 {
      _ = await early.next()
      await held.release()
    }
    let atSecond = await early.next()
    #expect(atSecond?.sessionsDone == 1)

    var late = await Updates(of: held.importer)
    #expect(await late.next() == atSecond)
    await held.releaseAll()
    #expect(await late.untilEnd() != nil)
  }

  @Test func twoListenersGetEveryPhase() async throws {
    let held = try HeldImport(Self.three)
    var listeners = [await Updates(of: held.importer), await Updates(of: held.importer)]
    for index in listeners.indices { _ = await listeners[index].next() }
    #expect(await held.importer.start(range: HistoryBench.range))
    let taken = await Self.drive(held, &listeners)
    #expect(taken[0].count == 6)
    #expect(taken[0] == taken[1])
    #expect(taken[0].map(\.sessionsDone) == [0, 0, 1, 2, 3, 3])
  }

  @Test func aListenerThatTakesNothingUntilTheEndGetsOnlyTheEnd() async throws {
    let held = try HeldImport(Self.three)
    await held.releaseAll()
    var slow = await Updates(of: held.importer)
    let summary = try await held.importer.run(range: HistoryBench.range)
    let last = await slow.next()
    #expect(last?.phase == .finished(summary, at: time(30)))
  }

  @Test func anImportIsNotStartedWhileOneRuns() async throws {
    let held = try HeldImport(Self.three)
    #expect(await held.importer.start(range: HistoryBench.range))
    #expect(await held.importer.start(range: HistoryBench.range) == false)

    let waiting = Task { try await held.importer.run(range: HistoryBench.range) }
    await held.releaseAll()
    let second = try await waiting.value

    let expected = try await Self.summary(of: Self.three)
    #expect(second.sessionsStored == 3)
    #expect(second.observationsStored == 0)
    #expect(try held.bench.stored().count == expected.observationsStored)
    #expect(try held.bench.imports.imports().count == 2)
  }

  @Test func anImportGoesOnWhenTheCallerOfStartIsCancelled() async throws {
    let held = try HeldImport(Self.three)
    var updates = await Updates(of: held.importer)
    _ = await updates.next()
    let (waiting, open) = AsyncStream.makeStream(of: Void.self)
    defer { open.finish() }
    let caller = Task {
      _ = await held.importer.start(range: HistoryBench.range)
      for await _ in waiting {}
    }
    _ = await updates.next()
    caller.cancel()
    await caller.value
    await held.releaseAll()

    let end = await updates.untilEnd()
    guard case .finished(let summary, _)? = end?.phase else {
      Issue.record("not finished: \(String(describing: end))")
      return
    }
    #expect(summary.sessionsStored == 3)
    #expect(try held.bench.imports.imports().count == 1)
  }

  @Test func stopEndsTheImportWithoutARecordAndKeepsWhatWasStored() async throws {
    let held = try HeldImport(Self.three)
    var updates = await Updates(of: held.importer)
    _ = await updates.next()
    #expect(await held.importer.start(range: HistoryBench.range))
    for _ in 0..<2 {
      _ = await updates.next()
      await held.release()
    }
    let afterFirst = await updates.next()
    #expect(afterFirst?.sessionsDone == 1)

    await held.importer.stop()
    await held.releaseAll()
    let end = await updates.untilEnd()
    #expect(end?.phase == .failed(.stopped, at: time(30)))
    #expect(try held.bench.imports.imports().isEmpty)
    #expect(try !held.bench.stored("ses_001").isEmpty)
    #expect(try held.bench.stored("ses_002").isEmpty)
    #expect(await held.importer.progress == end)
  }

  @Test func theFailureIsToldApartByWhereItWasThrown() async throws {
    let bench = try HistoryBench()
    let noList = bench.importer(
      FakeOpencode(Self.three) { _, _ in FakeOpencode.failure }, pace: 0)
    await #expect(throws: OpencodeError.self) { try await noList.run(range: HistoryBench.range) }
    #expect(await noList.progress?.phase == .failed(.opencodeFailed, at: time(30)))

    let stores = StoppingStores(bench: bench) { if $0 == .beforeInsert { throw Stop() } }
    let noStore = bench.importer(FakeOpencode(Self.three), observations: stores, imports: stores, pace: 0)
    await #expect(throws: Stop.self) { try await noStore.run(range: HistoryBench.range) }
    #expect(await noStore.progress?.phase == .failed(.storeFailed, at: time(30)))

    let empty = TimeRange(start: time(9), end: time(9))
    let nothing = bench.importer(FakeOpencode(Self.three), pace: 0)
    await #expect(throws: HistoryImportError.nothingToCover(empty)) { try await nothing.run(range: empty) }
    #expect(await nothing.progress?.phase == .failed(.nothingToCover, at: time(30)))
    #expect(await nothing.progress?.range == empty)

    #expect(try bench.imports.imports().isEmpty)
  }

  @Test func aSkippedSessionAndAnUnreadableEntryAreCounted() async throws {
    let old = SampleSession(id: "ses_000", created: time(1), updated: time(2))
    let history = Self.sessions(2) + [old]
    let list = FakeOpencode.list(
      Self.sessions(2).map(\.json) + [old.json, #"{"id":"ses_bad"}"#], next: nil)
    let held = try HeldImport(history) { call in
      if call.isSessionList && call.cursor == nil { return FakeOpencode.output(list) }
      return call.sessionID == "ses_002" ? FakeOpencode.failure : nil
    }
    await held.releaseAll()
    #expect(await held.importer.start(range: HistoryBench.range))
    var updates = await Updates(of: held.importer)
    let end = await updates.untilEnd()
    guard case .finished(let summary, _)? = end?.phase else {
      Issue.record("not finished: \(String(describing: end))")
      return
    }
    #expect(summary.skipped == [.commandFailed: 1, .unexpectedOutput: 1])
    #expect(end?.sessionsTotal == 3)
    #expect(end?.sessionsDone == 3)
    #expect(end?.sessionsSkipped == 2)
  }

  /// Sessions are read at 100 ms each, and a pace of 700 gives an update at every seventh.
  @Test func updatesWhileReadingAreAtLeastOnePaceApart() async throws {
    let held = try HeldImport(Self.sessions(30, untitled: 7), pace: 700, step: 100)
    var updates = await Updates(of: held.importer)
    _ = await updates.next()
    #expect(await held.importer.start(range: HistoryBench.range))
    _ = await updates.next()
    await held.release()
    _ = await updates.next()

    var given: [(progress: ImportProgress, at: Int64)] = []
    for number in 1...30 {
      await held.release()
      guard number % 7 == 0 else { continue }
      if let update = await updates.next() { given.append((update, held.clock.value)) }
    }
    held.releaseRecord()
    let end = await updates.untilEnd()

    #expect(given.map(\.progress.sessionsDone) == [7, 14, 21, 28])
    #expect(zip(given, given.dropFirst()).allSatisfy { $1.at - $0.at >= 700 })
    #expect(given.map(\.progress.recent.count) == [1, 2, 3, 3])
    #expect(given[0].progress.recent == [ImportedSession(title: nil, createdAt: time(9) + 7000)])
    #expect(
      given[3].progress.recent.map(\.title) == ["Sample title 28", "Sample title 21", "Sample title 14"])
    #expect(end?.sessionsDone == 30)
    guard case .finished? = end?.phase else {
      Issue.record("not finished: \(String(describing: end))")
      return
    }
  }

  /// Starts an import held at every step, and takes the updates up to the first of the sessions.
  private static func begin(_ held: HeldImport, _ updates: inout Updates) async {
    #expect(await held.importer.start(range: HistoryBench.range))
    _ = await updates.next()
    await held.release()
    _ = await updates.next()
  }

  /// Reads the sessions one by one, the clock moving by `taking(number)` for each, and gives the update of each.
  private static func read(
    _ held: HeldImport, _ updates: inout Updates, _ numbers: ClosedRange<Int>, taking: (Int) -> Int64
  ) async -> [ImportProgress] {
    var taken: [ImportProgress] = []
    for number in numbers {
      held.clock.advance(taking(number))
      await held.release()
      if let update = await updates.next() { taken.append(update) }
    }
    return taken
  }

  /// The first twenty sessions take 1 s each, the rest 100 s each.
  private static func unsteady(_ number: Int) -> Int64 { number <= 20 ? 1000 : 100_000 }

  @Test func timeLeftIsGivenFromTwentySessionsAndStopsWhenThePaceIsNotSteady() async throws {
    let held = try HeldImport(Self.sessions(100))
    var updates = await Updates(of: held.importer)
    _ = await updates.next()
    await Self.begin(held, &updates)

    let left = await Self.read(held, &updates, 1...22, taking: Self.unsteady).map(\.secondsLeft)
    #expect(left.prefix(19).allSatisfy { $0 == nil })
    #expect(left[19] == 120)
    #expect(left[20] == nil)
    #expect(left[21] == nil)

    await held.releaseAll()
    _ = await updates.untilEnd()
  }

  @Test func aSecondImportStartsWithTimeLeftAgain() async throws {
    let held = try HeldImport(Self.sessions(100), endOf: "ses_022")
    var updates = await Updates(of: held.importer)
    _ = await updates.next()
    await Self.begin(held, &updates)
    let first = await Self.read(held, &updates, 1...21, taking: Self.unsteady)
    #expect(first.last?.secondsLeft == nil)
    await held.release()
    await held.waitForEnd()
    await held.importer.stop()
    await held.releaseEnd()
    #expect(await updates.untilEnd()?.phase == .failed(.stopped, at: held.clock.value))

    await Self.begin(held, &updates)
    let second = await Self.read(held, &updates, 1...20, taking: { _ in 1000 }).map(\.secondsLeft)
    #expect(second.prefix(19).allSatisfy { $0 == nil })
    #expect(second[19] == 120)
    await held.releaseAll()
    _ = await updates.untilEnd()
  }

  @Test func noTimeIsGivenOnceTheImportHasEnded() async throws {
    let held = try HeldImport(Self.sessions(30))
    var updates = await Updates(of: held.importer)
    _ = await updates.next()
    await Self.begin(held, &updates)
    let reading = await Self.read(held, &updates, 1...30, taking: { _ in 1000 })
    #expect(reading[19].secondsLeft == 60)
    held.releaseRecord()
    let finished = await updates.untilEnd()
    guard case .finished? = finished?.phase else {
      Issue.record("not finished: \(String(describing: finished))")
      return
    }
    #expect(finished?.secondsLeft == nil)

    await Self.begin(held, &updates)
    let again = await Self.read(held, &updates, 1...25, taking: { _ in 1000 })
    #expect(again.last?.secondsLeft == 60)
    await held.importer.stop()
    await held.release()
    let failed = await updates.untilEnd()
    #expect(failed?.phase == .failed(.stopped, at: held.clock.value))
    #expect(failed?.secondsLeft == nil)
  }
}
