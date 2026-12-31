import Foundation

enum StopSignals {
  static let numbers = [SIGINT, SIGTERM]

  static func cancelling<Value: Sendable>(
    on numbers: [Int32] = numbers, _ work: @escaping @Sendable () async -> Value
  ) async -> Value {
    let task = Task { await work() }
    let sources = numbers.map { number in
      // An ignored signal would stay ignored in the programs that the work starts. One with a handler does not.
      signal(number) { _ in }
      let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
      source.setEventHandler { task.cancel() }
      source.activate()
      return source
    }
    let value = await task.value
    for source in sources { source.cancel() }
    return value
  }
}
