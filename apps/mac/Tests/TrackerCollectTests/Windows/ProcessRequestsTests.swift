import Dispatch
import Synchronization
import Testing

@testable import TrackerCollect

@Suite(.timeLimit(.minutes(1))) struct ProcessRequestsTests {
  @Test func anAnswerThatComesInTimeIsGiven() async {
    let requests = ProcessRequests.withStillClock(mayRead: { $0 == 41 })
    #expect(
      await requests.answer(of: 41, until: requests.end(in: .seconds(60))) { _ in "answer" } == .success("answer"))
  }

  @Test func aProcessThatMayNotBeReadGetsNoRequest() async {
    let requests = ProcessRequests.withStillClock(mayRead: { $0 == 41 })
    let answer = await requests.answer(of: 42, until: requests.end(in: .seconds(60))) { _ in
      Issue.record("It was asked")
      return "answer"
    }
    #expect(answer == .failure(.notAllowed))
  }

  @Test func aRequestThatNeverEndsIsLateAndNoOtherIsSentUntilItEnds() async {
    let limit = HeldLimit()
    let requests = ProcessRequests.withStillClock(after: limit.hold)
    let gate = DispatchSemaphore(value: 0)
    let end = requests.end(in: .seconds(60))
    async let first = requests.answer(of: 41, until: end) { _ in
      gate.wait()
      return 1
    }
    await limit.passFirst()
    #expect(await first == .failure(.late))
    let second = await requests.answer(of: 41, until: end) { _ in
      Issue.record("It was asked while the first request still ran")
      return 2
    }
    #expect(second == .failure(.late))
    gate.signal()
    while await requests.answer(of: 41, until: end, by: { _ in 3 }) != .success(3), !Task.isCancelled {
      await Task.yield()
    }
  }

  @Test func afterItsEndNothingIsAsked() async {
    let requests = ProcessRequests.withStillClock()
    let answer = await requests.answer(of: 41, until: requests.end(in: .zero)) { _ in
      Issue.record("It was asked")
      return 1
    }
    #expect(answer == .failure(.late))
  }

  @Test func aStoppedTaskWaitsForNoAnswer() async {
    let requests = ProcessRequests.withStillClock()
    let gate = DispatchSemaphore(value: 0)
    let (begun, continuation) = AsyncStream.makeStream(of: Void.self)
    let waiting = Task {
      await requests.answer(of: 41, until: requests.end(in: .seconds(60))) { _ in
        continuation.finish()
        gate.wait()
        return 1
      }
    }
    for await _ in begun {}
    waiting.cancel()
    #expect(await waiting.value == .failure(.late))
    gate.signal()
  }

  @Test func theLimitOfTheSystemEndsARequestThatHangs() async {
    let requests = ProcessRequests(mayRead: { _ in true })
    let gate = DispatchSemaphore(value: 0)
    let answer = await requests.answer(of: 41, until: requests.end(in: .milliseconds(20))) { _ in
      gate.wait()
      return 1
    }
    #expect(answer == .failure(.late))
    gate.signal()
  }
}

extension ProcessRequests {
  static func withStillClock(
    mayRead: @escaping @Sendable (Int32) -> Bool = { _ in true }, after: @escaping After = { _, _ in }
  ) -> ProcessRequests {
    let start = ContinuousClock.now
    return ProcessRequests(mayRead: mayRead, now: { start }, after: after)
  }
}

final class HeldLimit: Sendable {
  private struct State {
    var handlers: [@Sendable () -> Void] = []
    var hasPassed = false
  }

  private let state = Mutex(State())

  func hold(_ limit: Duration, _ handler: @escaping @Sendable () -> Void) {
    let hasPassed = state.withLock { state in
      state.handlers.append(handler)
      return state.hasPassed
    }
    if hasPassed { handler() }
  }

  func passFirst() async {
    while state.withLock({ $0.handlers.isEmpty }), !Task.isCancelled { await Task.yield() }
    state.withLock { $0.handlers.first }?()
  }

  func passAll() {
    let handlers = state.withLock { state in
      state.hasPassed = true
      return state.handlers
    }
    for handler in handlers { handler() }
  }
}
