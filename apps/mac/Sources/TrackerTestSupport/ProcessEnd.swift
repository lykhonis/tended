import Foundation

public final class ProcessEnd: Sendable {
  private let ended = AsyncStream.makeStream(of: Void.self)

  // `waitUntilExit` can miss the end of a process that was started on another thread.
  public init(watching process: Process) {
    process.terminationHandler = { [ended] _ in ended.continuation.finish() }
  }

  public func wait() async {
    for await _ in ended.stream {}
  }
}
