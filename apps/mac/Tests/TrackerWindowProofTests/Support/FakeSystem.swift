import Synchronization

@testable import TrackerWindowProof

final class FakeSystem: Sendable {
  private struct State {
    var prompts: [Bool] = []
    var pauses = 0
    var probes: [Bool] = []
  }

  private let state = Mutex(State())
  private let allowedAfter: Int?
  private let signature: CodeSignature
  private let answers: [Bool: ProbeAnswer]

  init(
    allowedAfter: Int?, signature: CodeSignature = .hardened,
    answers: [Bool: ProbeAnswer] = [false: .notLoaded, true: .notLoaded]
  ) {
    self.allowedAfter = allowedAfter
    self.signature = signature
    self.answers = answers
  }

  var prompts: [Bool] { state.withLock { $0.prompts } }
  var pauses: Int { state.withLock { $0.pauses } }
  var probes: [Bool] { state.withLock { $0.probes } }

  var system: ProofSystem {
    ProofSystem(
      isTrusted: { prompt in
        self.state.withLock { state in
          state.prompts.append(prompt)
          return self.allowedAfter.map { state.pauses >= $0 } ?? false
        }
      },
      pauseOneSecond: { self.state.withLock { $0.pauses += 1 } },
      signature: { self.signature },
      probe: { namesLibrary in
        self.state.withLock { $0.probes.append(namesLibrary) }
        return self.answers[namesLibrary] ?? .unclear("No answer")
      },
      systemIntegrity: { "Sample integrity status" })
  }
}
