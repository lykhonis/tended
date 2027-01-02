import Testing

@testable import TrackerWindowProof

@Suite struct LibraryProbeTests {
  @Test func theProbeSaysOneOfTwoWords() {
    #expect(LibraryProbe.word(forLibrary: "/sample/missing.dylib") == "not-loaded")
    #expect(LibraryProbe.word(forLibrary: "/usr/lib/libSystem.B.dylib") == "loaded")
  }

  @Test(
    arguments: [
      ("loaded\n", .loaded), ("not-loaded\n", .notLoaded), ("", .unclear("It printed nothing")),
      ("loaded not-loaded", .unclear("It printed neither of the two words")),
    ] as [(String, ProbeAnswer)])
  func onlyTheTwoWordsAreAnAnswer(printed: String, answer: ProbeAnswer) {
    #expect(ProbeAnswer(printed: printed) == answer)
  }

  @Test func onlyTheOneArgumentIsTheProbe() {
    #expect(LibraryProbe.isAsked(["--probe"]))
    #expect(!LibraryProbe.isAsked(["--probe", "--dry"]))
    #expect(!LibraryProbe.isAsked([]))
  }

  @Test func theVariableNamesTheLibraryOnlyWhenItIsAsked() {
    let given = ["HOME": "/sample", "DYLD_INSERT_LIBRARIES": "/sample/other.dylib"]
    #expect(LibraryProbe.environment(from: given, namesLibrary: false) == ["HOME": "/sample"])
    #expect(
      LibraryProbe.environment(from: given, namesLibrary: true)
        == ["HOME": "/sample", "DYLD_INSERT_LIBRARIES": "/usr/lib/libpcap.A.dylib"])
  }

  @Test func whatACommandPrintedIsRead() {
    #expect(Command.output(of: "/bin/echo", ["sample"], environment: [:]) == .success("sample\n"))
  }

  @Test(arguments: [
    ("/usr/bin/false", "It ended with the status 1"), ("/sample/missing", "It could not run (NSCocoaErrorDomain 4)"),
  ])
  func aCommandThatIsMissingOrFailsIsNoOutputAndNamesNoPath(path: String, reason: String) {
    #expect(Command.output(of: path, [], environment: [:]) == .failure(CommandFailure(reason: reason)))
  }

  @Test(.timeLimit(.minutes(1)), arguments: ["sleep 600", "trap '' TERM; while :; do :; done"])
  func aCommandThatDoesNotEndIsStopped(script: String) {
    let output = Command.output(of: "/bin/sh", ["-c", script], environment: [:], timeLimit: .milliseconds(200))
    #expect(output == .failure(CommandFailure(reason: "It did not end in time")))
  }
}
