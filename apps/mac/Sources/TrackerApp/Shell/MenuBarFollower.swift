import Observation

@MainActor
final class MenuBarFollower {
  private let ticker: any MenuBarTicking
  private let facts: @MainActor () -> MenuBarMotion.Facts
  private let readSessions: @MainActor () async -> Void
  private let wait: @Sendable (Duration) async throws -> Void

  private var waitsForAgent = false
  private var isReadAskedFor = false
  private var isReading = false
  private var nextReadAt = ContinuousClock.now
  private var spacing: Task<Void, Never>?
  private var reread: Task<Void, Never>?

  init(
    ticker: any MenuBarTicking, facts: @escaping @MainActor () -> MenuBarMotion.Facts,
    readSessions: @escaping @MainActor () async -> Void, wait: @escaping @Sendable (Duration) async throws -> Void
  ) {
    self.ticker = ticker
    self.facts = facts
    self.readSessions = readSessions
    self.wait = wait
  }

  func follow() async {
    for await facts in Observations(facts) where !Task.isCancelled { take(facts) }
    take(.atRest)
  }

  func stored() {
    guard waitsForAgent else { return }
    isReadAskedFor = true
    readWhenDue()
  }

  private func take(_ facts: MenuBarMotion.Facts) {
    if MenuBarMotion.moves(facts) { ticker.start() } else { ticker.stop() }
    let waited = waitsForAgent
    waitsForAgent = MenuBarMotion.waitsForAgent(facts)
    guard waitsForAgent != waited else { return }
    if waitsForAgent { beginReading() } else { giveUpReading() }
  }

  private func beginReading() {
    let rest = ContinuousClock.now.duration(to: nextReadAt)
    if rest > .zero { space(by: rest) }
    stored()
  }

  private func giveUpReading() {
    isReadAskedFor = false
    spacing?.cancel()
    reread?.cancel()
    (spacing, reread) = (nil, nil)
  }

  private func readWhenDue() {
    guard isReadAskedFor, !isReading, spacing == nil else { return }
    isReadAskedFor = false
    isReading = true
    nextReadAt = .now + MenuBarMotion.readSpacing
    space(by: MenuBarMotion.readSpacing)
    reread?.cancel()
    reread = after(MenuBarMotion.rereadAfter) { $0.stored() }
    Task {
      await readSessions()
      isReading = false
      if waitsForAgent { take(facts()) }
      readWhenDue()
    }
  }

  private func space(by length: Duration) {
    spacing = after(length) { follower in
      follower.nextReadAt = .now
      follower.spacing = nil
      follower.readWhenDue()
    }
  }

  private func after(_ length: Duration, _ action: @escaping @MainActor (MenuBarFollower) -> Void) -> Task<Void, Never>
  {
    Task {
      guard (try? await wait(length)) != nil, !Task.isCancelled else { return }
      action(self)
    }
  }
}
