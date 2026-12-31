@MainActor
struct MenuBarParts {
  let reduceMotion: any ReduceMotion
  let ticker: any MenuBarTicking
  let wait: @Sendable (Duration) async throws -> Void

  static var system: MenuBarParts {
    MenuBarParts(
      reduceMotion: SystemReduceMotion(), ticker: MenuBarTicker(), wait: { try await Task.sleep(for: $0) })
  }
}
