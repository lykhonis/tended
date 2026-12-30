import Foundation

/// Lets work end by itself when a terminal or the system asks this process to end.
enum StopSignals {
  /// Cancels the work at the first such signal. Gives the signal with what the work gave. Afterwards these signals do
  /// nothing: one can reach the process later than its source, and would end it with another status.
  static func cancelling<Value: Sendable>(
    _ work: @escaping @Sendable () async -> Value
  ) async -> (value: Value, signal: Int32?) {
    let (signals, received) = AsyncStream.makeStream(of: Int32.self)
    let task = Task { await work() }
    let sources = [SIGINT, SIGTERM, SIGHUP].map { number in
      // An ignored signal would stay ignored in the programs that the work starts. One with a handler does not.
      signal(number) { _ in }
      let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
      source.setEventHandler {
        received.yield(number)
        task.cancel()
      }
      source.activate()
      return source
    }
    let value = await task.value
    for source in sources { source.cancel() }
    received.finish()
    return (value, await signals.first { _ in true })
  }
}
