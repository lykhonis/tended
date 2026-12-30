import Foundation
import Synchronization
import TrackerCore

/// Runs the `opencode` that is installed on this Mac.
public final class OpencodeCommand: OpencodeRunning {
  /// How long a command may take, and the login shell that is asked for its `PATH`.
  public static let timeLimit = Duration.seconds(30)

  private let environment: [String: String]
  private let processExists: @Sendable (Int32) -> Bool
  private let timeLimit: Duration
  private let executable: Task<String?, Never>
  /// Where the service registers itself, once opencode has told it.
  private let stateFolder = Mutex<String?>(nil)

  /// Finds `opencode` once, on the `PATH` of the environment, else on the one that the login shell sets.
  public init(
    environment: [String: String], loginShell: String, processExists: @escaping @Sendable (Int32) -> Bool,
    timeLimit: Duration = OpencodeCommand.timeLimit
  ) {
    self.environment = environment
    self.processExists = processExists
    self.timeLimit = timeLimit
    executable = Task {
      await ExecutableSearch(environment: environment, loginShell: loginShell, timeLimit: timeLimit).find("opencode")
    }
  }

  public func run(_ arguments: [String]) async throws -> CommandOutput {
    guard OpencodeService.isNeeded(for: arguments) else { return try await execute(arguments) }
    guard let service = try await livingService() else { throw OpencodeError.notRunning }
    // Another program can have the process number or the address of a service that has ended.
    let info = try await execute(service.infoArguments, service.environment)
    guard service.isAnswer(info) else { throw OpencodeError.notRunning }
    let output = try await execute(service.naming(arguments), service.environment)
    guard output.exitCode == 0 || processExists(service.pid) else { throw OpencodeError.notRunning }
    return output
  }

  private func execute(_ arguments: [String], _ added: [String: String] = [:]) async throws -> CommandOutput {
    guard let executable = await executable.value else { throw OpencodeError.notFound }
    do {
      return try await ChildProcess.run(
        executable, arguments, environment: environment.merging(added) { _, added in added }, timeLimit: timeLimit)
    } catch is TimeLimitExceeded {
      throw OpencodeError.timedOut
    } catch CocoaError.fileNoSuchFile {
      throw OpencodeError.notFound
    }
  }

  /// The process of the background service, or `nil` when none is registered or the registered one has ended. It costs a
  /// read of a file, once opencode has told where that is.
  public func serviceProcess() async throws -> Int32? { try await livingService()?.pid }

  /// The registration of a service that has died can still be there.
  private func livingService() async throws -> OpencodeService? {
    guard let service = try OpencodeService.registered(in: await stateDirectory()), processExists(service.pid) else {
      return nil
    }
    return service
  }

  public func version() async throws -> String {
    let text = try await text(["--version"])
    guard let match = text.wholeMatch(of: /(?:opencode )?v?(\d+\.\d+\.\d+\S*)\s*/) else {
      throw OpencodeError.unexpectedOutput
    }
    return String(match.output.1)
  }

  public func configDirectory() async throws -> String {
    let folder = try await path("config")
    var isFolder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue else {
      throw OpencodeError.unexpectedOutput
    }
    return folder
  }

  private func stateDirectory() async throws -> String {
    if let known = stateFolder.withLock({ $0 }) { return known }
    let folder = try await path("state")
    stateFolder.withLock { $0 = folder }
    return folder
  }

  /// One of the folders that opencode lists by name.
  private func path(_ name: String) async throws -> String {
    for line in try await text(["debug", "paths"]).split(separator: "\n") {
      if let match = line.wholeMatch(of: /(\w+) +(\/.*)/), match.output.1 == name { return String(match.output.2) }
    }
    throw OpencodeError.unexpectedOutput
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
