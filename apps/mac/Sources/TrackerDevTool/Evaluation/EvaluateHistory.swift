import Foundation
import TrackerCollect
import TrackerCore
import TrackerSetup

/// The command that compares the calculation on the real history with an independent one.
enum EvaluateHistory {
  static let usage = "--from <day> --to <day> --mapping <file> --expected <file>"

  private enum Option: String, CaseIterable {
    case from = "--from"
    case to = "--to"
    case mapping = "--mapping"
    case expected = "--expected"
  }

  /// Names the option and not the file, because a path can tell whose work it is.
  private struct UnreadableFile: Error {
    let option: Option
  }

  static func run(_ arguments: [String], environment: [String: String]) async -> CommandResult {
    let timeZone = TimeZone.current.identifier
    guard let options = options(arguments), let first = options[.from], let last = options[.to],
      HistoryEvaluation.range(from: first, to: last, timeZone: timeZone) != nil
    else { return .wrongUsage(of: [.evaluateHistory]) }
    do {
      let mapping: [String: Int] = try read(.mapping, options)
      let expected: ClientHours = try read(.expected, options)
      let opencode = CancellableOpencode(
        opencode: OpencodeCommand(
          environment: environment, loginShell: LoginShell.ofCurrentUser(), processExists: ProcessCheck.exists))
      let (result, signal) = await StopSignals.cancelling {
        await inFolder { folder in
          try await HistoryEvaluation(
            databasePath: "\(folder)/tracker.sqlite", opencode: opencode, timeZone: timeZone,
            now: { Int64(Date().timeIntervalSince1970 * 1000) }
          ).run(from: first, to: last, mapping: mapping, expected: expected)
        }
      }
      // As a shell gives the status of a program that a signal has ended.
      return signal.map { CommandResult(exitCode: 128 + $0, errorOutput: result.errorOutput) } ?? result
    } catch let error as UnreadableFile {
      return CommandResult(
        exitCode: EXIT_FAILURE, errorOutput: "The file of \(error.option.rawValue) cannot be read.\n")
    } catch {
      return failure(error)
    }
  }

  /// The text of an error can hold a path or what opencode printed, so only its type is named.
  private static func failure(_ error: any Error) -> CommandResult {
    CommandResult(exitCode: EXIT_FAILURE, errorOutput: "The evaluation failed: \(type(of: error))\n")
  }

  /// Leaves nothing of the history on disk, or names the folders where it is.
  private static func inFolder(_ work: (String) async throws -> Evaluation) async -> CommandResult {
    var left: [String] = []
    var result: CommandResult
    do {
      left = try EvaluationFolder.removeDead()
      let folder = try EvaluationFolder.create()
      do {
        result = CommandResult(exitCode: EXIT_SUCCESS, output: try await work(folder.path).text)
      } catch is CancellationError {
        result = CommandResult(exitCode: EXIT_FAILURE)
      } catch {
        result = failure(error)
      }
      if !folder.remove() { left.append(folder.path) }
    } catch {
      result = failure(error)
    }
    guard !left.isEmpty else { return result }
    let folders = left.map { "Not removed, with titles and paths of the history in it: \($0)\n" }.joined()
    return CommandResult(exitCode: EXIT_FAILURE, output: result.output, errorOutput: result.errorOutput + folders)
  }

  /// Every option once with its value, and nothing else.
  private static func options(_ arguments: [String]) -> [Option: String]? {
    var options: [Option: String] = [:]
    var rest = arguments[...]
    while let name = rest.popFirst() {
      guard let option = Option(rawValue: name), let value = rest.popFirst(),
        options.updateValue(value, forKey: option) == nil
      else { return nil }
    }
    return options.count == Option.allCases.count ? options : nil
  }

  private static func read<Value: Decodable>(_ option: Option, _ options: [Option: String]) throws -> Value {
    do {
      return try JSONDecoder().decode(Value.self, from: Data(contentsOf: URL(filePath: options[option] ?? "")))
    } catch {
      throw UnreadableFile(option: option)
    }
  }
}
