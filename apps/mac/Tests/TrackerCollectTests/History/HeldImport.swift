import Dispatch
import Synchronization
import TrackerCollect
import TrackerCore

/// A clock that only the test moves.
final class TestClock: Sendable {
  private let milliseconds: Mutex<Int64>

  init(_ start: Int64) { milliseconds = Mutex(start) }

  var value: Int64 { milliseconds.withLock { $0 } }
  func advance(_ by: Int64) { milliseconds.withLock { $0 += by } }
  func set(_ time: Int64) { milliseconds.withLock { $0 = time } }
}

/// Lets a call through only when the test has released it, and holds it until then. Releases that come early are kept.
actor Hold {
  private var permits = 0
  private var waiting: [CheckedContinuation<Void, Never>] = []

  func pass() async {
    if permits > 0 {
      permits -= 1
    } else {
      await withCheckedContinuation { waiting.append($0) }
    }
  }

  func release(_ count: Int = 1) {
    for _ in 0..<count {
      if waiting.isEmpty { permits += 1 } else { waiting.removeFirst().resume() }
    }
  }
}

/// The updates of one listener, in order.
struct Updates {
  private var iterator: AsyncStream<ImportProgress?>.Iterator

  init(of importer: HistoryImporter) async {
    iterator = await importer.updates.makeAsyncIterator()
  }

  mutating func next() async -> ImportProgress? { await iterator.next() ?? nil }

  /// Takes updates up to the first one of the phase's kind.
  mutating func untilEnd() async -> ImportProgress? {
    while let update = await next() {
      switch update.phase {
      case .finished, .failed: return update
      case .listing, .reading: continue
      }
    }
    return nil
  }
}

/// An importer whose steps the test releases: the list, the messages of each session, and the record. Nothing is waited
/// for by time.
struct HeldImport {
  let bench: HistoryBench
  let importer: HistoryImporter
  let opencode: FakeOpencode
  let clock: TestClock
  /// The calls that read the messages of one session of these tests: two pages of user and of idle, one of synthetic.
  static let callsPerSession = 5

  private let hold = Hold()
  private let atEnd = Hold()
  private let reachedEnd = Hold()
  private let record = DispatchSemaphore(value: 0)

  /// `step` is what the clock moves by when a session is read. When `endOf` names a session, the last call that reads it
  /// is held too, so that a stop can come while no further call of that session is left to notice it.
  init(
    _ sessions: [SampleSession], pace: Int64 = 0, step: Int64 = 0, endOf: String? = nil,
    answer: @escaping @Sendable (HistoryCall) -> CommandOutput? = { _ in nil }
  ) throws {
    let bench = try HistoryBench()
    let clock = TestClock(HistoryBench.importedAt)
    let hold = hold
    let record = record
    let atEnd = atEnd
    let reachedEnd = reachedEnd
    let seen = Mutex<Set<String>>([])
    let calls = Mutex<[String: Int]>([:])
    opencode = FakeOpencode(sessions) { call, _ in
      if call.isSessionList {
        if call.cursor == nil {
          seen.withLock { $0 = [] }
          calls.withLock { $0 = [:] }
          await hold.pass()
        }
      } else if let id = call.sessionID {
        if seen.withLock({ $0.insert(id).inserted }) {
          await hold.pass()
          clock.advance(step)
        }
        if id == endOf,
          calls.withLock({
            $0[id, default: 0] += 1
            return $0[id]
          }) == Self.callsPerSession
        {
          await reachedEnd.release()
          await atEnd.pass()
        }
      }
      return answer(call)
    }
    let stores = StoppingStores(bench: bench) { if $0 == .beforeRecord { record.wait() } }
    importer = bench.importer(opencode, observations: stores, imports: stores, pace: pace, now: { clock.value })
    self.bench = bench
    self.clock = clock
  }

  func release() async { await hold.release() }
  /// Returns when the last call of the session `endOf` is held.
  func waitForEnd() async { await reachedEnd.pass() }
  func releaseEnd() async { await atEnd.release() }
  func releaseRecord() { record.signal() }

  /// Every step that is left.
  func releaseAll() async {
    await hold.release(10_000)
    await atEnd.release(10_000)
    for _ in 0..<10 { record.signal() }
  }
}
