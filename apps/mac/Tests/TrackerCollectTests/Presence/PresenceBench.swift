import Foundation
import Synchronization
import TrackerCollect
import TrackerCore
import TrackerStore

/// A database in a temporary folder of its own, removed with this value.
final class PresenceBench: Sendable {
  let store: ObservationStore
  let runs: RunStore
  private let folder: URL
  private let reported = Mutex<[(work: PresenceWork, error: String?)]>([])

  var failures: [String] { reported.withLock { $0.compactMap(\.error) } }

  /// What was reported last of this work: `nil` when it worked or was not tried.
  func failure(_ work: PresenceWork) -> String? { reported.withLock { $0.last { $0.work == work }?.error } }

  init() throws {
    folder = FileManager.default.temporaryDirectory.appending(path: "tracker-presence-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    let path = folder.appending(path: "tracker.sqlite").path(percentEncoded: false)
    let database = try TrackerDatabase(path: path)
    store = ObservationStore(database: database)
    runs = RunStore(database: database)
  }

  deinit {
    try? FileManager.default.removeItem(at: folder)
  }

  func monitor(
    _ system: FakePresence, store: (any ObservationStoring)? = nil, runs: (any RunRecording)? = nil
  ) -> PresenceMonitor {
    PresenceMonitor(
      system: system, store: store ?? self.store, runs: runs ?? self.runs, now: { system.now },
      report: { [self] work, outcome in
        let error: String? = if case .failure(let error) = outcome { String(describing: error) } else { nil }
        reported.withLock { $0.append((work, error)) }
      })
  }

  /// Runs a new monitor, as after a start of the app, until the steps are done.
  func run(
    from start: Int64 = time("10:00:30"), store: (any ObservationStoring)? = nil, runs: (any RunRecording)? = nil,
    _ steps: FakePresence.Step...
  ) async throws {
    let system = FakePresence(startingAt: start, steps)
    try await monitor(system, store: store, runs: runs).run()
    if let error = system.error { throw error }
  }

  func observations(_ kinds: ObservationKind...) throws -> [Observation] {
    try store.observations(ObservationQuery(kinds: Set(kinds.map(\.rawValue))))
  }

  /// `started_at|last_alive_at|stopped_at` of every run, in the order they were started.
  func runRows() throws -> [String] {
    let output = Pipe()
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/sqlite3")
    process.arguments = [
      "-readonly", folder.appending(path: "tracker.sqlite").path(percentEncoded: false),
      "SELECT started_at, last_alive_at, stopped_at FROM tracker_run ORDER BY rowid",
    ]
    process.standardOutput = output
    try process.run()
    let text = try output.fileHandleForReading.readToEnd() ?? Data()
    process.waitUntilExit()
    return String(decoding: text, as: UTF8.self).split(separator: "\n").map(String.init)
  }
}

/// Milliseconds since 1970 of a time on an invented day.
func time(_ clock: String, milliseconds: Int64 = 0) -> Int64 {
  let day: Int64 = 1_772_409_600_000
  let seconds = clock.split(separator: ":").reduce(Int64(0)) { $0 * 60 + (Int64($1) ?? 0) }
  return day + seconds * 1000 + milliseconds
}

/// A system whose clock, last input, sleeps and changes are given as steps. It takes a step only when the monitor
/// waits for the next event, so a check sees everything that came before it. As on a Mac, the times since the last
/// input and the last wake do not count what the computer slept.
final class FakePresence: PresenceSystem {
  enum Step: Sendable {
    case sample(at: Int64, lastInput: Int64)
    case sampleWithoutWakeTime(at: Int64, lastInput: Int64)
    /// A sleep the system sends no notification for.
    case asleep(from: Int64, until: Int64)
    case change(PresenceSignal, at: Int64)
    case check(@Sendable () throws -> Void)
    case waitUntilCancelled
  }

  private struct State {
    var now: Int64
    var steps: ArraySlice<Step>
    var sleeps: [Range<Int64>] = []
    var error: (any Error)?
  }

  private let zone: String
  private let state: Mutex<State>

  var now: Int64 { state.withLock { $0.now } }
  var error: (any Error)? { state.withLock { $0.error } }

  init(startingAt now: Int64, zone: String = "Europe/Madrid", _ steps: [Step]) {
    self.zone = zone
    state = Mutex(State(now: now, steps: steps[...]))
  }

  func timeZone() -> String { zone }

  func events() -> AsyncStream<PresenceEvent> {
    AsyncStream(unfolding: { [self] in await next() })
  }

  private func next() async -> PresenceEvent? {
    while let step = state.withLock({ $0.steps.popFirst() }) {
      switch step {
      case .sample(let at, let lastInput):
        return sample(at, lastInput, .success(awakeSeconds(from: lastWake, to: at)))
      case .sampleWithoutWakeTime(let at, let lastInput):
        return sample(at, lastInput, .failure(POSIXError(.ENOENT)))
      case .asleep(let from, let until):
        state.withLock { $0.sleeps.append(from..<until) }
      case .change(let signal, let at):
        return event(signal, at)
      case .check(let check):
        do { try check() } catch { state.withLock { $0.error = error } }
      case .waitUntilCancelled:
        try? await Task.sleep(for: .seconds(3600))
      }
    }
    return nil
  }

  private var lastWake: Int64 { state.withLock { $0.sleeps.last?.upperBound } ?? time("00:00:00") }

  private func awakeSeconds(from start: Int64, to end: Int64) -> Double {
    let asleep = state.withLock { $0.sleeps }.map { $0.clamped(to: start..<end).count }.reduce(0, +)
    return Double(end - start - Int64(asleep)) / 1000
  }

  private func sample(_ at: Int64, _ lastInput: Int64, _ sinceWake: Result<Double, POSIXError>) -> PresenceEvent {
    event(.minuteEnded(secondsSinceInput: awakeSeconds(from: lastInput, to: at), secondsSinceWake: sinceWake), at)
  }

  private func event(_ signal: PresenceSignal, _ at: Int64) -> PresenceEvent {
    state.withLock { $0.now = at }
    return PresenceEvent(signal: signal, at: at)
  }
}

struct WriteError: Error {}
struct ReadError: Error {}

/// The real store, with a record of what it was asked to insert and of how often observations were read. It fails at the
/// inserts and the reads it is given, each counted from 1.
final class FailingStore: ObservationStoring {
  private let store: ObservationStore
  private let failingCalls: Set<Int>
  private let failingReads: Set<Int>
  private let asked = Mutex<[[Observation]]>([])
  private let read = Mutex(0)

  var inserts: [[Observation]] { asked.withLock { $0 } }
  var reads: Int { read.withLock { $0 } }

  init(_ store: ObservationStore, failingCalls: Set<Int> = [], failingReads: Set<Int> = []) {
    self.store = store
    self.failingCalls = failingCalls
    self.failingReads = failingReads
  }

  func insert(_ observations: [Observation], receivedAt: Int64) throws -> Int {
    let call = asked.withLock {
      $0.append(observations)
      return $0.count
    }
    if failingCalls.contains(call) { throw WriteError() }
    return try store.insert(observations, receivedAt: receivedAt)
  }

  func store(_ batch: SpoolBatch) throws -> Int { try store.store(batch) }
  func observations(_ query: ObservationQuery) throws -> [Observation] {
    let call = read.withLock {
      $0 += 1
      return $0
    }
    if failingReads.contains(call) { throw ReadError() }
    return try store.observations(query)
  }

  func spoolPosition(file: String) throws -> Int64? { try store.spoolPosition(file: file) }
  func spoolFiles() throws -> Set<String> { try store.spoolFiles() }
  func forgetSpoolFile(_ file: String) throws { try store.forgetSpoolFile(file) }
  func ingestHealth() throws -> IngestHealth { try store.ingestHealth() }
}

/// The real store of runs, failing at the calls it is given, counted from 1.
struct FailingRuns: RunRecording {
  let runs: RunStore
  let failingCalls: Set<Int>
  private let calls = Counter()

  init(_ runs: RunStore, failingCalls: Set<Int>) {
    self.runs = runs
    self.failingCalls = failingCalls
  }

  func startRun(at: Int64) throws -> String {
    try failWhenAsked()
    return try runs.startRun(at: at)
  }

  func runAlive(id: String, at: Int64) throws {
    try failWhenAsked()
    try runs.runAlive(id: id, at: at)
  }

  func stopRun(id: String, at: Int64) throws {
    try failWhenAsked()
    try runs.stopRun(id: id, at: at)
  }

  private func failWhenAsked() throws {
    if failingCalls.contains(calls.next()) { throw WriteError() }
  }
}
