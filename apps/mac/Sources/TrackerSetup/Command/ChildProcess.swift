import Foundation
import System
import TrackerCore

struct TimeLimitExceeded: Error {}

enum ChildProcess {
  /// How long a program has to end by itself after it was asked to.
  private static let timeToEnd = Duration.seconds(1)

  /// Runs a program without input and gives what it printed when it ended. Throws `TimeLimitExceeded` when it did not
  /// end in time; the program is ended then, but not what it started itself, which can be a service others use.
  static func run(
    _ executable: String, _ arguments: [String], environment: [String: String], timeLimit: Duration
  ) async throws -> CommandOutput {
    // Waiting blocks, so each program gets a queue of its own.
    let queue = DispatchQueue(label: "child-process")
    return try await withCheckedThrowingContinuation { finished in
      queue.async {
        finished.resume(
          with: Result { try wait(for: executable, arguments, environment: environment, timeLimit: timeLimit) })
      }
    }
  }

  private static func wait(
    for executable: String, _ arguments: [String], environment: [String: String], timeLimit: Duration
  ) throws -> CommandOutput {
    // With a pipe, a program that this one leaves running would hold the end of the output back.
    let stdout = try unnamedFile()
    let stderr = try unnamedFile()
    let process = Process()
    process.executableURL = URL(filePath: executable)
    process.arguments = arguments
    process.environment = environment
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = stdout
    process.standardError = stderr
    let ended = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in ended.signal() }
    try process.run()
    guard ended.wait(atMost: timeLimit) else {
      process.terminate()
      if !ended.wait(atMost: timeToEnd) {
        kill(process.processIdentifier, SIGKILL)
        // Not without a limit: the system can hold a program back that waits for a disk.
        _ = ended.wait(atMost: timeToEnd)
      }
      throw TimeLimitExceeded()
    }
    return CommandOutput(
      exitCode: process.terminationStatus, stdout: try content(of: stdout), stderr: try content(of: stderr))
  }

  private static func unnamedFile() throws -> FileHandle {
    var path = Array("\(NSTemporaryDirectory())/command-output.XXXXXX".utf8CString)
    let descriptor = mkstemp(&path)
    guard descriptor >= 0 else { throw Errno(rawValue: errno) }
    unlink(path)
    return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
  }

  /// What is in the file now. A program left running can still write to it, at a position it shares with this handle,
  /// so this neither moves that position nor reads until there is no more.
  private static func content(of file: FileHandle) throws -> Data {
    var status = stat()
    guard fstat(file.fileDescriptor, &status) == 0 else { throw Errno(rawValue: errno) }
    var content = Data(count: Int(status.st_size))
    let count = try content.withUnsafeMutableBytes { buffer in
      try FileDescriptor(rawValue: file.fileDescriptor).read(fromAbsoluteOffset: 0, into: buffer)
    }
    return content.prefix(count)
  }
}

extension DispatchSemaphore {
  /// Whether the signal came in time.
  fileprivate func wait(atMost limit: Duration) -> Bool {
    wait(timeout: .now() + limit / .seconds(1)) == .success
  }
}
