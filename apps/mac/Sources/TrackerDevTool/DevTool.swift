import Foundation

/// Commands for the development of the app. None of them is part of the app.
@main
enum DevTool {
  enum Command: String, CaseIterable {
    case evaluateHistory = "evaluate-history"
    case sampleData = "sample-data"

    var usage: String {
      switch self {
      case .evaluateHistory: "\(rawValue) \(EvaluateHistory.usage)"
      case .sampleData: "\(rawValue) \(SampleData.usage)"
      }
    }
  }

  static func main() async {
    let result = await run(Array(CommandLine.arguments.dropFirst()), environment: ProcessInfo.processInfo.environment)
    FileHandle.standardOutput.write(Data(result.output.utf8))
    FileHandle.standardError.write(Data(result.errorOutput.utf8))
    exit(result.exitCode)
  }

  static func run(_ arguments: [String], environment: [String: String]) async -> CommandResult {
    switch arguments.first.flatMap(Command.init) {
    case .evaluateHistory: await EvaluateHistory.run(Array(arguments.dropFirst()), environment: environment)
    case .sampleData:
      SampleData.run(
        Array(arguments.dropFirst()), environment: environment, now: Int64(Date().timeIntervalSince1970 * 1000),
        timeZone: TimeZone.current.identifier, launch: ReplacedProcess.run)
    case nil: .wrongUsage(of: Command.allCases)
    }
  }
}

struct CommandResult: Equatable {
  let exitCode: Int32
  var output = ""
  var errorOutput = ""

  static func wrongUsage(of commands: [DevTool.Command]) -> CommandResult {
    CommandResult(exitCode: EX_USAGE, errorOutput: "Usage:\n" + commands.map { "  \($0.usage)\n" }.joined())
  }
}
