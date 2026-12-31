import Foundation
import Synchronization
import Testing
import TrackerCollect
import TrackerCore
import TrackerTestSupport

@testable import TrackerStore

private struct FedPresence: PresenceSystem {
  let fed = AsyncStream.makeStream(of: PresenceEvent.self)

  func events() throws -> AsyncStream<PresenceEvent> { fed.stream }
  func timeZone() -> String { "Europe/Madrid" }

  func report(_ signal: PresenceSignal, at: Int64) { fed.continuation.yield(PresenceEvent(signal: signal, at: at)) }
}

@Suite struct LoadWaitTests {
  private static let lengthOfTheRead: TimeInterval = 5.5

  private func hold(_ database: TrackerDatabase) async -> AsyncThrowingStream<Void, any Error> {
    let (began, reportBegan) = AsyncStream.makeStream(of: Void.self)
    let (ended, reportEnded) = AsyncThrowingStream.makeStream(of: Void.self)
    Thread {
      let read = Result {
        try database.queue.read { _ in
          reportBegan.finish()
          Thread.sleep(forTimeInterval: Self.lengthOfTheRead)
        }
      }
      reportBegan.finish()
      switch read {
      case .success: reportEnded.finish()
      case .failure(let error): reportEnded.finish(throwing: error)
      }
    }.start()
    for await _ in began {}
    return ended
  }

  private func wait(until condition: () throws -> Bool) async throws {
    for _ in 0..<3000 {
      if try condition() { return }
      try await Task.sleep(for: .milliseconds(10))
    }
  }

  @Test func whatHappensDuringALongReadIsStoredAfterItWithItsOwnTime() async throws {
    let folder = try TemporaryFolder(prefix: "tracker-presence")
    let database = try TrackerDatabase(path: "\(folder.path)/tracker.sqlite")
    let store = ObservationStore(database: database)
    let presence = FedPresence()
    let clock = Mutex(time("10:00:30"))
    let failures = Mutex<[String]>([])
    let monitor = PresenceMonitor(
      system: presence, store: store, runs: RunStore(database: database), now: { clock.withLock { $0 } },
      report: { work, outcome in
        if case .failure(let error) = outcome { failures.withLock { $0.append("\(work): \(error)") } }
      })
    let recording = Task { try await monitor.run() }
    let ofTheStart = 1
    try await wait { try store.observations(ObservationQuery()).count == ofTheStart }

    let read = await hold(database)
    clock.withLock { $0 = time("10:05:00") }
    presence.report(.screenLocked, at: time("10:00:58"))
    presence.report(.screenUnlocked, at: time("10:00:59"))
    presence.report(.minuteEnded(secondsSinceInput: 0.5, secondsSinceWake: .success(600)), at: time("10:01:00"))
    for try await _ in read {}

    try await wait { try store.observations(ObservationQuery()).count == ofTheStart + 3 }
    let stored = try store.observations(ObservationQuery()).filter { $0.data.kind != .timezoneChanged }
    #expect(
      stored.map(\.data) == [
        .inputMinute(lastInputAt: time("10:00:59", milliseconds: 500)), .screenLocked, .screenUnlocked,
      ])
    #expect(stored.map(\.at) == [time("10:00:00"), time("10:00:58"), time("10:00:59")])
    let day = TimeRange(start: time("00:00:00"), end: time("23:59:59"))
    let input = try CalculationLoader(database: database).calculationInput(range: day, now: day.end, config: nil)
    #expect(input.appRuns.map(\.lastAliveAt) == [time("10:01:00")])
    #expect(failures.withLock { $0 }.isEmpty)
    recording.cancel()
    try await recording.value
  }
}
