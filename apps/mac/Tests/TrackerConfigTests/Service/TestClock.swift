import Foundation
import Synchronization

/// A clock on which a wait takes no real time. What happens during a wait is given beforehand.
final class TestClock: Sendable {
  typealias Work = @Sendable () async -> Void

  static let quiet = Duration.milliseconds(300)
  static let second = Duration.seconds(2)

  private struct State {
    /// 13:00 UTC, when it is the next day already in Auckland.
    var now: Int64 = 1_777_899_600_000
    var waits: [Duration] = []
    var isFolderNeverQuiet = false
    var during: [Duration: [Work]] = [:]
  }

  static let start = State().now

  private let state = Mutex(State())

  var now: Int64 { state.withLock { $0.now } }
  var waits: [Duration] { state.withLock { $0.waits } }

  /// The work for the next wait of this length that has none yet.
  func during(_ duration: Duration, _ work: @escaping Work) {
    state.withLock { $0.during[duration, default: []].append(work) }
  }

  /// From now on, no look follows a change, so a test can see what a call alone has done.
  func keepLooksAway() { state.withLock { $0.isFolderNeverQuiet = true } }

  func forgetWork() { state.withLock { $0.during = [:] } }

  func pass(milliseconds: Int64) { state.withLock { $0.now += milliseconds } }

  func wait(_ duration: Duration) async throws {
    let work = try state.withLock { state -> Work? in
      if state.isFolderNeverQuiet, duration == Self.quiet { throw CancellationError() }
      state.waits.append(duration)
      guard let first = state.during[duration]?.first else { return nil }
      state.during[duration]?.removeFirst()
      return first
    }
    await work?()
    try Task.checkCancellation()
    pass(milliseconds: Int64(duration / .milliseconds(1)))
  }
}
