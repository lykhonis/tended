protocol WindowObserving: Sendable {
  func stop()
}

struct WindowFollower: Sendable {
  static let attempts = 40

  let observes: @Sendable (Int32) -> Bool
  let retryDelay: Duration
  let onChange: @Sendable () -> Void
  let observe: @Sendable (_ processID: Int32, _ onChange: @escaping @Sendable () -> Void) -> (any WindowObserving)?

  func follow(_ appsInFront: AsyncStream<Int32>) async {
    var current: Task<Void, Never>?
    for await processID in appsInFront {
      current?.cancel()
      await current?.value
      onChange()
      current = Task { await observeUntilCancelled(processID) }
    }
    current?.cancel()
    await current?.value
  }

  private func observeUntilCancelled(_ processID: Int32) async {
    guard let observer = await firstAnswer(of: processID) else { return }
    let (never, _) = AsyncStream.makeStream(of: Never.self)
    for await _ in never {}
    observer.stop()
  }

  private func firstAnswer(of processID: Int32) async -> (any WindowObserving)? {
    for attempt in 0..<Self.attempts where !Task.isCancelled {
      if observes(processID), let observer = observe(processID, onChange) {
        if attempt > 0 { onChange() }
        return observer
      }
      // A cancelled pause ends the loop by its condition.
      try? await Task.sleep(for: retryDelay)
    }
    return nil
  }
}
