import Foundation

struct CommandFailure: Error, Equatable {
  let reason: String
}

enum Command {
  private static let largestOutput = 65_536

  static func output(
    of executable: String, _ arguments: [String], environment: [String: String], timeLimit: Duration = .seconds(10)
  ) -> Result<String, CommandFailure> {
    let process = Process()
    let output = Pipe()
    let ended = DispatchSemaphore(value: 0)
    process.executableURL = URL(filePath: executable)
    process.arguments = arguments
    process.environment = environment
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    process.terminationHandler = { _ in ended.signal() }
    do {
      try process.run()
    } catch {
      return .failure(CommandFailure(reason: "It could not run (\(error.domainAndCode))"))
    }
    guard ended.wait(timeout: .now() + timeLimit / .seconds(1)) == .success else {
      kill(process.processIdentifier, SIGKILL)
      return .failure(CommandFailure(reason: "It did not end in time"))
    }
    guard process.terminationStatus == 0 else {
      return .failure(CommandFailure(reason: "It ended with the status \(process.terminationStatus)"))
    }
    return .success(content(of: output))
  }

  private static func content(of output: Pipe) -> String {
    let descriptor = output.fileHandleForReading.fileDescriptor
    // A program that the command left running holds the pipe open, and a read until its end would wait for it.
    _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
    var bytes = [UInt8](repeating: 0, count: largestOutput)
    let count = read(descriptor, &bytes, largestOutput)
    return String(decoding: bytes.prefix(max(0, count)), as: UTF8.self)
  }
}
