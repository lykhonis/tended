import Foundation
import Testing
import TrackerCollect

@Suite struct ProcessCheckTests {
  @Test func aRunningProcessExists() {
    #expect(ProcessCheck.exists(getpid()))
  }

  @Test func aProcessOfAnotherUserExists() {
    #expect(ProcessCheck.exists(1))
  }

  @Test func aProcessThatEndedDoesNotExist() throws {
    let process = try Process.run(URL(filePath: "/usr/bin/true"), arguments: [])
    process.waitUntilExit()
    #expect(!ProcessCheck.exists(process.processIdentifier))
  }
}
