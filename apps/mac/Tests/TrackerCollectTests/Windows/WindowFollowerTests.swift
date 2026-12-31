import Synchronization
import Testing

@testable import TrackerCollect

@Suite(.timeLimit(.minutes(1))) struct WindowFollowerTests {
  @Test func anAppInFrontIsToldAndObservedAndTheOneBeforeIsLeft() async {
    let bench = FollowerBench()
    let task = bench.follow()
    bench.fronts.yield(41)
    await bench.waitUntil { $0.observed == [41] }
    bench.fronts.yield(42)
    await bench.waitUntil { $0.observed == [42] && $0.stopped == [41] }
    #expect(bench.state.changes == 2)
    bench.tellChange(of: 42)
    #expect(bench.state.changes == 3)
    bench.fronts.finish()
    await task.value
    #expect(bench.state.stopped == [41, 42])
  }

  @Test func anAppThatMayNotBeObservedIsNeverAsked() async {
    let bench = FollowerBench(allowed: [42])
    let task = bench.follow()
    bench.fronts.yield(41)
    await bench.waitUntil { $0.changes == 1 }
    bench.fronts.yield(42)
    await bench.waitUntil { $0.observed == [42] }
    bench.fronts.finish()
    await task.value
    #expect(bench.state.asked == [42])
  }

  @Test func anAppThatDoesNotAnswerYetIsAskedAgainAndThenTold() async {
    let bench = FollowerBench(refusals: 2)
    let task = bench.follow()
    bench.fronts.yield(41)
    await bench.waitUntil { $0.observed == [41] && $0.changes == 2 }
    #expect(bench.state.asked == [41, 41, 41])
    bench.fronts.finish()
    await task.value
  }

  @Test func anAppThatNeverAnswersIsNotAskedForever() async {
    let bench = FollowerBench(refusals: .max)
    let task = bench.follow()
    bench.fronts.yield(41)
    await bench.waitUntil { $0.asked.count == WindowFollower.attempts }
    bench.fronts.yield(42)
    await bench.waitUntil { $0.asked.contains(42) }
    #expect(bench.state.asked.filter { $0 == 41 }.count == WindowFollower.attempts)
    bench.fronts.finish()
    await task.value
  }
}

private final class FollowerBench: Sendable {
  struct State {
    var changes = 0
    var asked: [Int32] = []
    var observed: [Int32] = []
    var stopped: [Int32] = []
    var refusals: Int
  }

  let fronts: AsyncStream<Int32>.Continuation
  private let apps: AsyncStream<Int32>
  private let allowed: Set<Int32>
  private let current: Mutex<State>
  private let handlers = Mutex<[Int32: @Sendable () -> Void]>([:])

  init(allowed: Set<Int32> = [41, 42], refusals: Int = 0) {
    (apps, fronts) = AsyncStream.makeStream(of: Int32.self)
    self.allowed = allowed
    current = Mutex(State(refusals: refusals))
  }

  var state: State { current.withLock { $0 } }

  func tellChange(of processID: Int32) { handlers.withLock { $0[processID] }?() }

  func follow() -> Task<Void, Never> {
    let follower = WindowFollower(
      observes: allowed.contains, retryDelay: .milliseconds(1),
      onChange: { self.current.withLock { $0.changes += 1 } },
      observe: { processID, onChange in
        let isRefused = self.current.withLock { state in
          state.asked.append(processID)
          state.refusals -= 1
          return state.refusals >= 0
        }
        if isRefused { return nil }
        self.handlers.withLock { $0[processID] = onChange }
        self.current.withLock { $0.observed.append(processID) }
        return FakeObserver {
          self.current.withLock { state in
            state.observed.removeAll { $0 == processID }
            state.stopped.append(processID)
          }
        }
      })
    let apps = apps
    return Task { await follower.follow(apps) }
  }

  func waitUntil(_ isReached: (State) -> Bool) async {
    while !isReached(state), !Task.isCancelled { await Task.yield() }
  }
}

private struct FakeObserver: WindowObserving {
  let onStop: @Sendable () -> Void

  func stop() { onStop() }
}
