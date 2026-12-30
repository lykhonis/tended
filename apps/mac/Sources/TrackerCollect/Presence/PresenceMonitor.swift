import Foundation
import TrackerCore

/// Records when the owner used the computer, when it was locked or asleep, its time zone, and when the app was running.
/// Input the owner made while tracking was paused is not recorded; everything else is.
public actor PresenceMonitor {
  private let system: any PresenceSystem
  private let store: any ObservationStoring
  private let runs: any RunRecording
  private let now: @Sendable () -> Int64
  private let report: @Sendable (PresenceWork, Result<Void, any Error>) -> Void

  private var runID: String?
  private var lastTimeZone: String?
  private var unstored: [Observation] = []

  // Writing to the database blocks, so it gets a queue of its own.
  private let queue = DispatchSerialQueue(label: "presence-monitor")
  public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

  /// `now` gives milliseconds since 1970 in UTC. `report` gets how each work went each time it is
  /// done, and the monitor goes on after a failure. An observation that could not be stored is tried again with the
  /// next one, each minute and at the stop.
  public init(
    system: any PresenceSystem,
    store: any ObservationStoring,
    runs: any RunRecording,
    now: @escaping @Sendable () -> Int64,
    report: @escaping @Sendable (PresenceWork, Result<Void, any Error>) -> Void
  ) {
    self.system = system
    self.store = store
    self.runs = runs
    self.now = now
    self.report = report
  }

  /// Records until the task is cancelled, then stops the running time. To stop cleanly, cancel the task and wait for
  /// it. Run it once. Throws when the system's events cannot be observed.
  public func run() async throws {
    let events = try system.events()
    let startedAt = now()
    startRun(at: startedAt)
    recordTimeZone(system.timeZone(), at: startedAt)
    for await event in events {
      record(event, startedAt: startedAt)
    }
    storeObservations()
    if let runID { attempt(.runningTime) { try runs.stopRun(id: runID, at: now()) } }
  }

  private func record(_ event: PresenceEvent, startedAt: Int64) {
    switch event.signal {
    case .minuteEnded(let secondsSinceInput, let secondsSinceWake):
      if runID == nil { startRun(at: startedAt) }
      if let runID { attempt(.runningTime) { try runs.runAlive(id: runID, at: event.at) } }
      if let sinceWake = attempt(.wakeTime, secondsSinceWake.get),
        let minute = PresenceSampling.inputMinute(
          at: event.at, secondsSinceInput: secondsSinceInput, secondsSinceWake: sinceWake),
        case .inputMinute(let lastInputAt) = minute.data,
        !isPaused(at: lastInputAt)
      {
        insert(minute)
      } else {
        storeObservations()
      }
    case .screenLocked: insert(.screenLocked, at: event.at)
    case .screenUnlocked: insert(.screenUnlocked, at: event.at)
    case .systemSlept: insert(.systemSlept, at: event.at)
    case .systemWoke: insert(.systemWoke, at: event.at)
    case .timeZoneChanged(let identifier): recordTimeZone(identifier, at: event.at)
    }
  }

  // Reads the store each time, so it is asked only for a minute that would be written.
  // Input that is not recorded cannot be recorded later, so a failed read counts as no pause.
  private func isPaused(at: Int64) -> Bool {
    let query = ObservationQuery(kinds: Set(PauseHistory.kinds.map(\.rawValue)))
    guard let observations = attempt(.pauses, { try store.observations(query) }) else { return false }
    return PauseHistory(observations: observations).isPaused(at: at)
  }

  private func startRun(at: Int64) {
    runID = attempt(.runningTime) { try runs.startRun(at: at) }
  }

  // The system also reports a change when the time zone stays the same.
  private func recordTimeZone(_ identifier: String, at: Int64) {
    guard identifier != lastTimeZone else { return }
    lastTimeZone = identifier
    insert(.timezoneChanged(identifier: identifier), at: at)
  }

  private func insert(_ data: ObservationData, at: Int64) {
    insert(Observation(id: UUID().uuidString, source: .presence, at: at, sessionID: nil, data: data))
  }

  private func insert(_ observation: Observation) {
    // The store would refuse an invalid one each time, and with it all that wait beside it.
    do { try observation.validate() } catch { return report(.storage, .failure(error)) }
    unstored.append(observation)
    storeObservations()
  }

  private func storeObservations() {
    guard !unstored.isEmpty, attempt(.storage, { try store.insert(unstored, receivedAt: now()) }) != nil else { return }
    unstored = []
  }

  @discardableResult
  private func attempt<Value>(_ work: PresenceWork, _ action: () throws -> Value) -> Value? {
    do {
      let value = try action()
      report(work, .success(()))
      return value
    } catch {
      report(work, .failure(error))
      return nil
    }
  }
}
