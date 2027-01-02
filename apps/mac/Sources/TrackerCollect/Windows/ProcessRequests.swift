import Dispatch
import Synchronization

package enum RequestFailure: Error, Sendable, Equatable { case notAllowed, late }

package final class ProcessRequests: Sendable {
  package typealias After = @Sendable (_ limit: Duration, _ handler: @escaping @Sendable () -> Void) -> Void

  private let mayRead: @Sendable (_ processID: Int32) -> Bool
  let now: @Sendable () -> ContinuousClock.Instant
  private let after: After
  private let queue = DispatchQueue(label: "process-requests")
  private let isBusy = Atomic(false)

  package init(
    mayRead: @escaping @Sendable (_ processID: Int32) -> Bool,
    now: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now },
    after: @escaping After = { limit, handler in
      DispatchQueue.global().asyncAfter(deadline: .now() + limit / .seconds(1), execute: handler)
    }
  ) {
    self.mayRead = mayRead
    self.now = now
    self.after = after
  }

  package func end(in limit: Duration) -> ContinuousClock.Instant { now() + limit }

  package func answer<Answer: Sendable>(
    of processID: Int32, until end: ContinuousClock.Instant, by request: @escaping @Sendable (Duration) -> Answer
  ) async -> Result<Answer, RequestFailure> {
    guard mayRead(processID) else { return .failure(.notAllowed) }
    let left = now().duration(to: end)
    guard left > .zero,
      isBusy.compareExchange(expected: false, desired: true, ordering: .acquiringAndReleasing).exchanged
    else { return .failure(.late) }
    let first = FirstResult<Result<Answer, RequestFailure>>()
    queue.async {
      let answer = request(left)
      self.isBusy.store(false, ordering: .releasing)
      first.settle(.success(answer))
    }
    after(left) { first.settle(.failure(.late)) }
    return await withTaskCancellationHandler {
      await first.value()
    } onCancel: {
      first.settle(.failure(.late))
    }
  }
}

private final class FirstResult<Value: Sendable>: Sendable {
  private enum State {
    case open
    case awaited(CheckedContinuation<Value, Never>)
    case settled(Value)
  }

  private let state = Mutex(State.open)

  func settle(_ value: Value) {
    let waiting: CheckedContinuation<Value, Never>? = state.withLock { state in
      switch state {
      case .settled: return nil
      case .open:
        state = .settled(value)
        return nil
      case .awaited(let continuation):
        state = .settled(value)
        return continuation
      }
    }
    waiting?.resume(returning: value)
  }

  func value() async -> Value {
    await withCheckedContinuation { continuation in
      let settled: Value? = state.withLock { state in
        if case .settled(let value) = state { return value }
        state = .awaited(continuation)
        return nil
      }
      if let settled { continuation.resume(returning: settled) }
    }
  }
}
