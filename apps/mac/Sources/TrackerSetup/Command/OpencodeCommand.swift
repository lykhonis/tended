import Foundation
import TrackerCore

/// Runs the `opencode` that is installed on this Mac.
public struct OpencodeCommand: OpencodeRunning {
  /// How long a command may take, and the login shell that is asked for its `PATH`.
  public static let timeLimit = Duration.seconds(30)

  private let environment: [String: String]
  private let timeLimit: Duration
  private let executable: Task<String?, Never>

  /// Finds `opencode` once, on the `PATH` of the environment, else on the one that the login shell sets.
  public init(environment: [String: String], loginShell: String, timeLimit: Duration = Self.timeLimit) {
    self.environment = environment
    self.timeLimit = timeLimit
    executable = Task {
      await ExecutableSearch(environment: environment, loginShell: loginShell, timeLimit: timeLimit).find("opencode")
    }
  }

  public func run(_ arguments: [String]) async throws -> CommandOutput {
    guard let executable = await executable.value else { throw OpencodeError.notFound }
    do {
      return try await ChildProcess.run(executable, arguments, environment: environment, timeLimit: timeLimit)
    } catch is TimeLimitExceeded {
      throw OpencodeError.timedOut
    } catch CocoaError.fileNoSuchFile {
      throw OpencodeError.notFound
    }
  }

  public func version() async throws -> String {
    let text = try await text(["--version"])
    guard let match = text.wholeMatch(of: /(?:opencode )?v?(\d+\.\d+\.\d+\S*)\s*/) else {
      throw OpencodeError.unexpectedOutput
    }
    return String(match.output.1)
  }

  public func configDirectory() async throws -> String {
    let text = try await text(["debug", "paths"])
    guard let match = text.firstMatch(of: /(?m)^config +(\/.*)$/) else { throw OpencodeError.unexpectedOutput }
    let folder = String(match.output.1)
    var isFolder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue else {
      throw OpencodeError.unexpectedOutput
    }
    return folder
  }

  private func text(_ arguments: [String]) async throws -> String {
    guard let text = try await String(validating: run(arguments).successfulOutput(), as: UTF8.self) else {
      throw OpencodeError.unexpectedOutput
    }
    return text
  }
}

extension CommandOutput {
  /// What the command printed, when it reported no failure.
  func successfulOutput() throws -> Data {
    guard exitCode == 0 else {
      throw OpencodeError.commandFailed(exitCode: exitCode, stderr: String(decoding: stderr, as: UTF8.self))
    }
    return stdout
  }
}
