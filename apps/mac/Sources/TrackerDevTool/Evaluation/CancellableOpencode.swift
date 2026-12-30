import TrackerCore

/// Stops waiting for `opencode` as soon as the task is cancelled. The command itself, which only reads, runs to its end.
struct CancellableOpencode: OpencodeRunning {
  let opencode: any OpencodeRunning

  func run(_ arguments: [String]) async throws -> CommandOutput {
    let (outputs, finished) = AsyncThrowingStream.makeStream(of: CommandOutput.self)
    Task {
      do {
        finished.yield(try await opencode.run(arguments))
        finished.finish()
      } catch {
        finished.finish(throwing: error)
      }
    }
    for try await output in outputs { return output }
    throw CancellationError()
  }

  func version() async throws -> String { try await opencode.version() }
  func configDirectory() async throws -> String { try await opencode.configDirectory() }
}
