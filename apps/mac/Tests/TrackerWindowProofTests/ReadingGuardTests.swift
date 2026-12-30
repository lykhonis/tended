import Testing
import TrackerCore

@testable import TrackerWindowProof

@Suite struct ReadingGuardTests {
  private let guardian = ReadingGuard(started: [41, 42])

  private func reading(document: String? = nil, webAddressApps: [String]) -> WindowReading {
    WindowReading(
      app: "dev.example.editor", appName: "Editor", webAddressApps: webAddressApps, declaresWebAddresses: true,
      manifestParent: "dev.example.parent", startAddress: "http://allowed.localhost/", title: "Tended proof",
      document: document, documentKind: document == nil ? nil : .file,
      tab: .tab(address: "http://allowed.localhost/a?b", title: "Tended proof"))
  }

  @Test(arguments: [nil, "/private/tmp/tended-proof/a.txt"])
  func aProcessTheProofStartedIsKeptWhole(document: String?) {
    let given = reading(document: document, webAddressApps: ["com.google.Chrome"])
    #expect(guardian.reading(at: 5, processID: 42) { given }.timed == TimedReading(at: 5, content: .reading(given)))
  }

  @Test(arguments: [0, 1, 43, -42] as [Int32])
  func anyOtherProcessIsSkippedAndNotRead(processID: Int32) {
    let kept = guardian.reading(at: 5, processID: processID) {
      Issue.record("It was read")
      return reading(webAddressApps: [])
    }
    #expect(kept.timed == TimedReading(at: 5, content: .skipped))
  }

  @Test(arguments: [
    (
      ["dev.example.browser", "com.google.Chrome", "com.googlecode.iterm2"],
      ["com.google.Chrome", "com.googlecode.iterm2"]
    ),
    (["com.googlecode.iterm2", "dev.example.browser"], ["com.googlecode.iterm2"]),
    (["dev.example.browser", "dev.example.other"], ["proof.other-browser"]),
    ([], []),
  ])
  func onlyTheAppsOfTheProofAreNamed(listed: [String], kept: [String]) {
    let content = guardian.reading(at: 5, processID: 41) { reading(webAddressApps: listed) }.timed.content
    #expect(content == .reading(reading(webAddressApps: kept)))
  }
}
