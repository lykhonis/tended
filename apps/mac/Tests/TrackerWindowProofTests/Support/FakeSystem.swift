import Foundation
import Synchronization
import TrackerCore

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
  private let desk: FakeDesk
  private let pages: FakePages
  private let tabReader: (@Sendable (TabRoute) -> any TabReading)?

  init(
    allowedAfter: Int?, signature: CodeSignature = .hardened,
    answers: [Bool: ProbeAnswer] = [false: .notLoaded, true: .notLoaded],
    desk: FakeDesk = FakeDesk(invented: "/sample/invented", installed: []), pages: FakePages = FakePages(),
    tabReader: (@Sendable (TabRoute) -> any TabReading)? = nil
  ) {
    self.pages = pages
    self.tabReader = tabReader
    self.allowedAfter = allowedAfter
    self.signature = signature
    self.answers = answers
    self.desk = desk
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
      signature: { self.signature },
      probe: { namesLibrary in
        self.state.withLock { $0.probes.append(namesLibrary) }
        return self.answers[namesLibrary] ?? .unclear("No answer")
      },
      systemIntegrity: { "Sample integrity status" },
      now: { self.desk.now },
      pause: { duration in
        self.state.withLock { $0.pauses += 1 }
        try Task.checkCancellation()
        await self.desk.pause(duration)
      },
      processorSeconds: { self.desk.processorSeconds },
      processes: desk.processes.table, guardian: desk.guardian, windows: desk, apps: desk,
      tabReader: { self.tabReader?($0) ?? FakeTabReader(route: $0, desk: self.desk, onLate: $1) },
      chrome: FakeDriver(desk: desk),
      pages: pages, invented: desk.invented)
  }
}
