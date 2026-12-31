import Dispatch

enum Blocking {
  private static let queue = DispatchQueue(label: "blocking-work", attributes: .concurrent)

  // Work that waits would hold a thread of the shared pool, which has only one for each core.
  nonisolated(nonsending) static func run<Value: Sendable, Failure: Error>(
    _ work: @Sendable () throws(Failure) -> Value
  ) async throws(Failure) -> Value {
    try await withTaskExecutorPreference(queue) { () async throws(Failure) -> Value in try await perform(work) }
  }

  @concurrent private static func perform<Value: Sendable, Failure: Error>(
    _ work: @Sendable () throws(Failure) -> Value
  ) async throws(Failure) -> Value {
    try work()
  }
}
