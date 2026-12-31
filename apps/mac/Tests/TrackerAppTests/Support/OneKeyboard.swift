import Testing

// AppKit offers a key that a window leaves unused to the key window of the application, which may be of another suite.
struct OneKeyboard: SuiteTrait, TestScoping {
  @TaskLocal static var isHeld = false
  private static let turns = Turns()

  func provideScope(
    for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void
  ) async throws {
    try await Self.turns.alone {
      try await Self.$isHeld.withValue(true) { try await function() }
    }
  }
}

extension Trait where Self == OneKeyboard {
  static var oneKeyboard: Self { Self() }
}

actor Turns {
  private var isTaken = false
  private var waiting: [CheckedContinuation<Void, Never>] = []

  nonisolated func alone(_ work: @Sendable () async throws -> Void) async throws {
    await take()
    do {
      try await work()
    } catch {
      await giveBack()
      throw error
    }
    await giveBack()
  }

  private func take() async {
    guard isTaken else {
      isTaken = true
      return
    }
    await withCheckedContinuation { waiting.append($0) }
  }

  private func giveBack() {
    if waiting.isEmpty { isTaken = false } else { waiting.removeFirst().resume() }
  }
}
