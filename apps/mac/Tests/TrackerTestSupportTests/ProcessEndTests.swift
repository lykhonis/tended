import Foundation
import Testing

@testable import TrackerTestSupport

@Suite(.timeLimit(.minutes(1))) struct ProcessEndTests {
  @Test func theEndOfAProcessThatHasEndedAlreadyIsStillTold() async throws {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/true")
    let end = ProcessEnd(watching: process)
    try process.run()
    while process.isRunning { try await Task.sleep(for: .milliseconds(5)) }
    await end.wait()
  }

  @Test func theWaitLastsUntilTheProcessEnds() async throws {
    let process = Process()
    process.executableURL = URL(filePath: "/bin/cat")
    process.standardInput = Pipe()
    let end = ProcessEnd(watching: process)
    try process.run()
    process.terminate()
    await end.wait()
    #expect(!process.isRunning)
  }
}
