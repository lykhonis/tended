import Synchronization
import TrackerCollect
import TrackerCore

@testable import TrackerApp

extension ImportProgress {
  static func sample(
    _ phase: ImportPhase = .reading, done: Int = 0, total: Int? = nil, skipped: Int = 0,
    recent: [ImportedSession] = [], secondsLeft: Int? = nil
  ) -> ImportProgress {
    ImportProgress(
      range: TimeRange(start: 0, end: 86_400_000), phase: phase, sessionsDone: done, sessionsTotal: total,
      sessionsSkipped: skipped, recent: recent, secondsLeft: secondsLeft)
  }
}

final class FakeHistoryImporter: HistoryImporting {
  enum Call: Equatable {
    case start(TimeRange)
    case stop
  }

  private struct Shown {
    var progress: ImportProgress?
    var listeners: [AsyncStream<ImportProgress?>.Continuation] = []
  }

  let startResult = SharedValue(true)
  let refusesAfterFirstStart = SharedValue(false)
  private let shown = Mutex(Shown())
  private let made = Mutex<[Call]>([])
  private let streams = Mutex(0)
  private let refused = Mutex(0)

  var streamsGiven: Int { streams.withLock { $0 } }
  var refusals: Int { refused.withLock { $0 } }

  var calls: [Call] { made.withLock { $0 } }

  var progress: ImportProgress? {
    get { shown.withLock { $0.progress } }
    set {
      shown.withLock {
        $0.progress = newValue
        for listener in $0.listeners { listener.yield(newValue) }
      }
    }
  }

  var updates: AsyncStream<ImportProgress?> {
    streams.withLock { $0 += 1 }
    return shown.withLock {
      let (updates, listener) = AsyncStream.makeStream(of: ImportProgress?.self, bufferingPolicy: .bufferingNewest(1))
      listener.yield($0.progress)
      $0.listeners.append(listener)
      return updates
    }
  }

  func start(range: TimeRange) async -> Bool {
    let refuses = made.withLock { calls in
      let hasStarted = calls.contains { if case .start = $0 { true } else { false } }
      calls.append(.start(range))
      return hasStarted && refusesAfterFirstStart.value
    }
    guard !refuses else {
      refused.withLock { $0 += 1 }
      return false
    }
    return startResult.value
  }

  func stop() async { made.withLock { $0.append(.stop) } }
}
