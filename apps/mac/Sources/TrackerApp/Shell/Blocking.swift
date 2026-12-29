enum Blocking {
  /// Runs work that waits for the disk or for another process away from the main thread.
  @concurrent static func run<Value: Sendable, Failure: Error>(
    _ work: @Sendable () throws(Failure) -> Value
  ) async throws(Failure) -> Value {
    try work()
  }
}
