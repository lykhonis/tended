import Synchronization

@testable import TrackerWindowProof

final class FakeSystem: Sendable {
  private struct State {
    var prompts: [Bool] = []
    var pauses = 0
  }

  private let state = Mutex(State())
  private let allowedAfter: Int?

  init(allowedAfter: Int?) {
    self.allowedAfter = allowedAfter
  }

  var prompts: [Bool] { state.withLock { $0.prompts } }
  var pauses: Int { state.withLock { $0.pauses } }

  var system: ProofSystem {
    ProofSystem(
      isTrusted: { prompt in
        self.state.withLock { state in
          state.prompts.append(prompt)
          return self.allowedAfter.map { state.pauses >= $0 } ?? false
        }
      },
      pauseOneSecond: { self.state.withLock { $0.pauses += 1 } })
  }
}
