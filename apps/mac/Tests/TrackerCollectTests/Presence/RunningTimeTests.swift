import Foundation
import Testing
import TrackerCollect
import TrackerCore

@Suite struct RunningTimeTests {
  private let bench: PresenceBench
  private let start = time("10:00:30")
  private let idle = time("09:00:00")

  init() throws {
    bench = try PresenceBench()
  }

  @Test func theRunningTimeMovesForwardEachMinute() async throws {
    try await bench.run(
      from: start,
      .check { [bench, start] () throws in #expect(try bench.runRows() == ["\(start)|\(start)|"]) },
      .sample(at: time("10:01:00"), lastInput: idle),
      .check { [bench, start] () throws in #expect(try bench.runRows() == ["\(start)|\(time("10:01:00"))|"]) },
      .sample(at: time("10:02:06"), lastInput: idle),
      .check { [bench, start] () throws in #expect(try bench.runRows() == ["\(start)|\(time("10:02:06"))|"]) })
  }

  @Test func aCancelledMonitorStopsTheRunningTime() async throws {
    let (sampled, continuation) = AsyncStream.makeStream(of: Void.self)
    let monitor = bench.monitor(
      FakePresence(
        startingAt: start,
        [
          .sample(at: time("10:01:00"), lastInput: idle), .check { continuation.finish() }, .waitUntilCancelled,
        ]))
    let running = Task { try await monitor.run() }
    for await _ in sampled {}
    let alive = "\(start)|\(time("10:01:00"))|"
    #expect(try bench.runRows() == [alive])

    running.cancel()
    try await running.value
    #expect(try bench.runRows() == [alive + "\(time("10:01:00"))"])
    #expect(bench.failures.isEmpty)
  }

  @Test func eachStartIsARunOfItsOwn() async throws {
    try await bench.run(from: time("10:00:30"))
    try await bench.run(from: time("10:00:50"))
    let (first, second) = (time("10:00:30"), time("10:00:50"))
    #expect(try bench.runRows() == ["\(first)|\(first)|\(first)", "\(second)|\(second)|\(second)"])
  }
}
