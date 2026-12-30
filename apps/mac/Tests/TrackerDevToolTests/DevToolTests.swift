import Testing
import TrackerTestSupport

@testable import TrackerDevTool

@Suite struct DevToolTests {
  @Test(arguments: [[], ["evaluate"], ["--from", "2026-01-05"], [""]])
  func anUnknownCommandExitsWith64AndTheListOfCommands(arguments: [String]) async {
    let result = await DevTool.run(arguments, environment: [:])
    #expect(result.exitCode == 64)
    #expect(result.output.isEmpty)
    for command in DevTool.Command.allCases { #expect(result.errorOutput.contains(command.rawValue)) }
  }

  @Test(arguments: [
    [], ["--from", "2026-01-05"],
    ["--from", "2026-01-05", "--to", "2026-01-06", "--mapping", "m.json", "--expected"],
    ["--from", "2026-01-05", "--to", "2026-01-06", "--mapping", "m.json", "--expected", "e.json", "--keep", "yes"],
    ["--from", "2026-01-05", "--from", "2026-01-05", "--to", "2026-01-06", "--mapping", "m", "--expected", "e"],
    ["--from", "2026-02-30", "--to", "2026-03-02", "--mapping", "m.json", "--expected", "e.json"],
    ["--from", "2026-01-06", "--to", "2026-01-05", "--mapping", "m.json", "--expected", "e.json"],
  ])
  func anEvaluationWithoutItsOptionsExitsWith64(options: [String]) async {
    let result = await DevTool.run(["evaluate-history"] + options, environment: [:])
    #expect(result.exitCode == 64)
    #expect(result.errorOutput.contains("--mapping <file>"))
  }

  @Test func anInputFileThatCannotBeReadIsNamedByItsOption() async throws {
    let folder = try TemporaryFolder(prefix: "tracker-dev-tool")
    let missing = "\(folder.path)/secret-client.json"
    let result = await DevTool.run(
      ["evaluate-history", "--from", "2026-01-05", "--to", "2026-01-06", "--mapping", missing, "--expected", missing],
      environment: [:])
    #expect(result.exitCode == 1)
    #expect(result.errorOutput.contains("--mapping"))
    #expect(!result.errorOutput.contains("secret-client"))
  }
}
