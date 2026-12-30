import Foundation
import Testing
import TrackerTestSupport

/// The built tool, because the command takes the place of its process.
@Suite struct ReplacedProcessTests {
  private func run(_ command: String...) throws -> (process: Process, output: String, sandbox: TemporaryFolder) {
    let sandbox = try TemporaryFolder(prefix: "tracker-dev-tool")
    let process = BuiltTool.process(
      ["sample-data", "--then"] + command,
      environment: ["TRACKER_SANDBOX": sandbox.path, "PATH": "/usr/bin:/bin"])
    let output = Pipe()
    process.standardOutput = output
    try process.run()
    let text = String(decoding: try output.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
    process.waitUntilExit()
    return (process, text, sandbox)
  }

  @Test func theCommandRunsInTheProcessOfTheToolAfterTheSampleIsStored() throws {
    let (process, output, sandbox) = try run("sh", "-c", #"echo "$$ $TRACKER_SANDBOX"; exit 7"#)
    #expect(output == "\(process.processIdentifier) \(sandbox.path)\n")
    #expect(process.terminationReason == .exit && process.terminationStatus == 7)
    #expect(try sandbox.entries().contains("app-config/config.yaml"))
  }

  @Test func theCommandCanBeInterrupted() throws {
    let process = try run("sh", "-c", "kill -INT $$; kill -TERM $$; exit 7").process
    #expect(process.terminationReason == .uncaughtSignal && process.terminationStatus == SIGINT)
  }

  @Test func aCommandThatDoesNotExistIsAFailure() throws {
    #expect(try run("no-such-command").process.terminationStatus == 127)
  }
}
