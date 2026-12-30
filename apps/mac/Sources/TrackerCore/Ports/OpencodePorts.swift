import Foundation

public struct CommandOutput: Sendable, Equatable {
  public let exitCode: Int32
  public let stdout: Data
  public let stderr: Data

  public init(exitCode: Int32, stdout: Data, stderr: Data) {
    self.exitCode = exitCode
    self.stdout = stdout
    self.stderr = stderr
  }
}

extension CommandOutput {
  /// What the command printed, when it reported no failure.
  public func successfulOutput() throws -> Data {
    guard exitCode == 0 else {
      throw OpencodeError.commandFailed(exitCode: exitCode, stderr: String(decoding: stderr, as: UTF8.self))
    }
    return stdout
  }
}

public enum OpencodeError: Error, Equatable {
  /// There is no `opencode` to run.
  case notFound
  /// The command needs the background service of opencode, and none runs.
  case notRunning
  /// The background service has registered itself, and its registration cannot be read. It may run or not.
  case unreadableRegistration(RegistrationFault)
  /// `opencode` did not end in time and was ended.
  case timedOut
  /// `opencode` printed something else than it was asked for.
  case unexpectedOutput
  /// `opencode` ran and reported a failure.
  case commandFailed(exitCode: Int32, stderr: String)
}

/// Why a registration cannot be read. It tells nothing of what is in the file, which holds a password.
public enum RegistrationFault: Sendable, Equatable {
  /// The system does not give the file.
  case mayNotBeRead
  case notInKnownForm
}

public protocol OpencodeRunning: Sendable {
  /// Runs `opencode` with these arguments as given, never through a shell, in the environment of the app. An exit code
  /// other than 0 is part of the output, not an error. It never starts the background service of opencode, which would
  /// keep the environment of the app for every terminal: without a running one, a command that needs it is not run and
  /// this throws `notRunning`.
  func run(_ arguments: [String]) async throws -> CommandOutput

  /// The version number, such as `2.6.7`.
  func version() async throws -> String

  /// The configuration folder of opencode, an absolute path to an existing folder.
  func configDirectory() async throws -> String
}
