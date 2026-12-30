import Testing
import TrackerCollect
import TrackerCore

/// A failed write is reported and stops nothing else.
@Suite struct PresenceFailureTests {
  private let bench: PresenceBench
  private let start = time("10:00:30")

  init() throws {
    bench = try PresenceBench()
  }

  @Test func failedObservationsAreStoredAtTheNextMinuteAsTheyWere() async throws {
    let store = FailingStore(bench.store, failingCalls: [1, 2, 3])
    try await bench.run(
      from: start, store: store,
      .change(.screenLocked, at: time("10:00:40")),
      .change(.systemSlept, at: time("10:00:41")),
      .check { [bench] () throws in
        #expect(try bench.store.observations(ObservationQuery()).isEmpty)
        #expect(bench.failures == ["WriteError()", "WriteError()", "WriteError()"])
      },
      .sample(at: time("10:01:00"), lastInput: time("09:00:00")),
      .check { [bench, start] () throws in
        let stored = try bench.store.observations(ObservationQuery())
        #expect(
          stored.map(\.data) == [.timezoneChanged(identifier: "Europe/Madrid"), .screenLocked, .systemSlept])
        #expect(stored.map(\.at) == [start, time("10:00:40"), time("10:00:41")])
        #expect(stored == store.inserts[2])
      },
      .sample(at: time("10:02:00"), lastInput: time("09:00:00")))
    #expect(store.inserts.map(\.count) == [1, 2, 3, 3])
    #expect(store.inserts[0] == Array(store.inserts[2].prefix(1)))
    #expect(bench.failures.count == 3)
    #expect(try bench.runRows() == ["\(start)|\(time("10:02:00"))|\(time("10:02:00"))"])
  }

  @Test func failedObservationsAreTriedOnceMoreAtACleanStop() async throws {
    let store = FailingStore(bench.store, failingCalls: [1, 2])
    try await bench.run(from: start, store: store, .change(.screenLocked, at: time("10:00:40")))
    #expect(
      try bench.store.observations(ObservationQuery()).map(\.data) == [
        .timezoneChanged(identifier: "Europe/Madrid"), .screenLocked,
      ])
    #expect(store.inserts.count == 3)
  }

  @Test func anObservationTheStoreCanNeverTakeHoldsUpNoOther() async throws {
    try await bench.run(
      .change(.screenLocked, at: -1), .change(.screenUnlocked, at: time("10:00:41")))
    #expect(try bench.observations(.screenLocked, .screenUnlocked).map(\.data) == [.screenUnlocked])
    #expect(bench.failures.count == 1)
  }

  @Test func aRunThatCouldNotStartIsStartedAtTheNextMinute() async throws {
    try await bench.run(
      from: start, runs: FailingRuns(bench.runs, failingCalls: [1]),
      .check { [bench] () throws in #expect(try bench.runRows().isEmpty) },
      .sample(at: time("10:01:00"), lastInput: time("10:00:35")))
    #expect(bench.failures == ["WriteError()"])
    #expect(try bench.runRows() == ["\(start)|\(time("10:01:00"))|\(time("10:01:00"))"])
    #expect(try bench.observations(.inputMinute).count == 1)
  }

  @Test func aFailedSignOfLifeAndAFailedStopAreReported() async throws {
    try await bench.run(
      from: start, runs: FailingRuns(bench.runs, failingCalls: [2, 4]),
      .sample(at: time("10:01:00"), lastInput: time("10:00:35")),
      .sample(at: time("10:02:00"), lastInput: time("10:00:35")))
    #expect(bench.failures == ["WriteError()", "WriteError()"])
    #expect(try bench.runRows() == ["\(start)|\(time("10:02:00"))|"])
  }

  @Test func eachWorkIsReportedAsItsOwn() async throws {
    try await bench.run(
      from: start, runs: FailingRuns(bench.runs, failingCalls: [2, 3, 4]),
      .sample(at: time("10:01:00"), lastInput: time("10:00:35")),
      .check { [bench] in
        #expect(bench.failure(.runningTime) == "WriteError()")
        #expect(bench.failure(.storage) == nil)
      },
      .sampleWithoutWakeTime(at: time("10:02:00"), lastInput: time("10:01:35")),
      .check { [bench] in
        #expect(bench.failure(.runningTime) == "WriteError()")
        #expect(bench.failure(.wakeTime) != nil)
      },
      .sample(at: time("10:03:00"), lastInput: time("10:02:35")))
    #expect(bench.failure(.runningTime) == nil)
    #expect(bench.failure(.wakeTime) == nil)
    #expect(try bench.observations(.inputMinute).count == 2)
  }

  @Test func aMinuteIsWrittenWithoutReadingTheStore() async throws {
    let store = FailingStore(bench.store)
    try await bench.run(
      from: start, store: store,
      .sample(at: time("10:01:00"), lastInput: time("10:00:45")),
      .sample(at: time("10:02:00"), lastInput: time("10:01:45")),
      .sample(at: time("10:03:00"), lastInput: time("10:02:45")))
    #expect(
      try bench.observations(.inputMinute).map(\.at) == [time("10:00:00"), time("10:01:00"), time("10:02:00")])
    #expect(store.reads == 0)
    #expect(bench.failures.isEmpty)
  }

  @Test func eventsThatCannotBeObservedAreAnError() async throws {
    struct Broken: PresenceSystem {
      func events() throws -> AsyncStream<PresenceEvent> { throw WriteError() }
      func timeZone() -> String { "Europe/Madrid" }
    }
    let monitor = PresenceMonitor(
      system: Broken(), store: bench.store, runs: bench.runs, now: { 0 }, report: { _, _ in })
    await #expect(throws: WriteError.self) { try await monitor.run() }
    #expect(try bench.runRows().isEmpty)
  }
}
