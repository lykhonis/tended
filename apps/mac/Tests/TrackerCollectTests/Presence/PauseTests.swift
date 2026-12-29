import Testing
import TrackerCollect
import TrackerCore

@Suite struct PauseTests {
  private let bench: PresenceBench
  private let start = time("10:00:30")

  init() throws {
    bench = try PresenceBench()
  }

  @Test func whilePausedNoMinuteIsWritten() async throws {
    try await bench.run(
      from: start,
      pause(.pauseStarted, at: time("10:00:40")),
      .sample(at: time("10:01:00"), lastInput: time("10:00:45")),
      .sample(at: time("10:02:00"), lastInput: time("10:01:45")))
    #expect(try minutes().isEmpty)
    #expect(bench.failures.isEmpty)
  }

  @Test func whilePausedEverythingElseIsWritten() async throws {
    try await bench.run(
      from: start,
      pause(.pauseStarted, at: time("10:00:35")),
      .change(.screenLocked, at: time("10:00:40")),
      .change(.screenUnlocked, at: time("10:00:41")),
      .change(.systemSlept, at: time("10:00:42")),
      .change(.systemWoke, at: time("10:00:43")),
      .change(.timeZoneChanged(identifier: "Asia/Tokyo"), at: time("10:00:44")),
      .sample(at: time("10:01:00"), lastInput: time("10:00:45")))
    let stored = try bench.store.observations(ObservationQuery()).filter { $0.source == .presence }
    #expect(
      stored.map(\.data) == [
        .timezoneChanged(identifier: "Europe/Madrid"), .screenLocked, .screenUnlocked, .systemSlept, .systemWoke,
        .timezoneChanged(identifier: "Asia/Tokyo"),
      ])
    #expect(try bench.runRows() == ["\(start)|\(time("10:01:00"))|\(time("10:01:00"))"])
  }

  @Test func theFirstSampleAfterThePauseIsWritten() async throws {
    try await bench.run(
      pause(.pauseStarted, at: time("10:00:40")),
      .sample(at: time("10:01:00"), lastInput: time("10:00:45")),
      pause(.pauseEnded, at: time("10:01:30")),
      .sample(at: time("10:02:00"), lastInput: time("10:01:45")),
      .sample(at: time("10:03:00"), lastInput: time("10:02:45")))
    #expect(try minutes() == [time("10:01:00"), time("10:02:00")])
  }

  @Test func inputBeforeAPauseInTheSameMinuteIsWritten() async throws {
    try await bench.run(
      pause(.pauseStarted, at: time("10:00:59")),
      .sample(at: time("10:01:00"), lastInput: time("10:00:45")))
    #expect(try minutes() == [time("10:00:00")])
  }

  @Test func inputDuringAPauseThatEndedBeforeTheSampleIsNotWritten() async throws {
    try await bench.run(
      pause(.pauseStarted, at: time("10:00:40")),
      pause(.pauseEnded, at: time("10:01:30")),
      .sample(at: time("10:02:00"), lastInput: time("10:01:10")))
    #expect(try minutes().isEmpty)
  }

  @Test func aPauseBetweenTheEndOfAMinuteAndItsSampleLeavesTheMinute() async throws {
    try await bench.run(
      pause(.pauseStarted, at: time("10:01:01")),
      .sample(at: time("10:01:03"), lastInput: time("10:00:45")))
    #expect(try minutes() == [time("10:00:00")])
  }

  @Test func inputAtTheStartOfAPauseIsPausedAndAtItsEndIsNot() async throws {
    try await bench.run(
      pause(.pauseStarted, at: time("10:00:45")),
      pause(.pauseEnded, at: time("10:01:45")),
      .sample(at: time("10:01:00"), lastInput: time("10:00:45")),
      .sample(at: time("10:02:00"), lastInput: time("10:01:45")))
    #expect(try minutes() == [time("10:01:00")])
  }

  @Test func aPauseThatStartedBetweenTheSampleAndTheLookChangesNothing() async throws {
    try store(.pauseStarted, at: time("10:01:10"))
    try await lookLate(.sample(at: time("10:01:00"), lastInput: time("10:00:45")))
    #expect(try minutes() == [time("10:00:00")])
  }

  @Test func aPauseThatEndedBetweenTheSampleAndTheLookStillHoldsForItsInput() async throws {
    try store(.pauseStarted, at: time("10:00:40"))
    try store(.pauseEnded, at: time("10:01:10"))
    try await lookLate(.sample(at: time("10:01:00"), lastInput: time("10:00:45")))
    #expect(try minutes().isEmpty)
  }

  @Test func withoutAPauseEveryMinuteIsWritten() async throws {
    try await bench.run(
      .sample(at: time("10:01:00"), lastInput: time("10:00:45")),
      .sample(at: time("10:02:00"), lastInput: time("10:01:45")))
    #expect(try minutes() == [time("10:00:00"), time("10:01:00")])
  }

  @Test func afterAnEndedPauseEveryMinuteIsWritten() async throws {
    try store(.pauseStarted, at: time("09:00:00"))
    try store(.pauseEnded, at: time("09:30:00"))
    try await bench.run(
      .sample(at: time("10:01:00"), lastInput: time("10:00:45")),
      .sample(at: time("10:02:00"), lastInput: time("10:01:45")))
    #expect(try minutes() == [time("10:00:00"), time("10:01:00")])
  }

  @Test func aPauseFromBeforeARestartStillHolds() async throws {
    let ninetyDays: Int64 = 90 * 86_400_000
    try await bench.run(from: start - ninetyDays, pause(.pauseStarted, at: start - ninetyDays + 1000))
    try await bench.run(from: start, .sample(at: time("10:01:00"), lastInput: time("10:00:45")))
    #expect(try minutes().isEmpty)
  }

  @Test func aFailedReadIsReportedOnceAndTheMinuteIsWritten() async throws {
    try store(.pauseStarted, at: time("09:00:00"))
    try await bench.run(
      store: FailingStore(bench.store, failingReads: [1]), .sample(at: time("10:01:00"), lastInput: time("10:00:45")))
    #expect(try minutes() == [time("10:00:00")])
    #expect(bench.failures == ["ReadError()"])
  }

  @Test func whatCouldNotBeStoredIsTriedAgainWhilePaused() async throws {
    try await bench.run(
      store: FailingStore(bench.store, failingCalls: [2]),
      pause(.pauseStarted, at: time("10:00:35")),
      .change(.screenLocked, at: time("10:00:40")),
      .sample(at: time("10:01:00"), lastInput: time("10:00:45")),
      .check { [bench] () throws in #expect(try bench.observations(.screenLocked).count == 1) })
    #expect(try minutes().isEmpty)
  }

  @Test func theStoreIsReadOnlyWhenAMinuteWouldBeWritten() async throws {
    let store = FailingStore(bench.store)
    try await bench.run(
      store: store,
      .sample(at: time("10:01:00"), lastInput: time("09:00:00")),
      .sample(at: time("10:02:06"), lastInput: time("10:01:45")),
      .change(.screenLocked, at: time("10:02:10")),
      .check { #expect(store.reads == 0) },
      .sample(at: time("10:03:00"), lastInput: time("10:02:45")),
      .check { #expect(store.reads == 1) })
  }

  /// Runs a monitor whose clock is 20 seconds past the time of each event when it handles it.
  private func lookLate(_ steps: FakePresence.Step...) async throws {
    let system = FakePresence(startingAt: start, steps)
    try await PresenceMonitor(
      system: system, store: bench.store, runs: bench.runs, now: { system.now + 20_000 },
      report: { if case .failure(let error) = $1 { Issue.record(error) } }
    ).run()
  }

  /// The starts of the stored minutes.
  private func minutes() throws -> [Int64] { try bench.observations(.inputMinute).map(\.at) }

  private func pause(_ data: ObservationData, at: Int64) -> FakePresence.Step {
    .check { [self] () throws in try store(data, at: at) }
  }

  private func store(_ data: ObservationData, at: Int64) throws {
    let observation = Observation(
      id: "\(data.kind.rawValue)-\(at)", source: .manual, at: at, sessionID: nil, data: data)
    _ = try bench.store.insert([observation], receivedAt: at)
  }
}
