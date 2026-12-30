import Foundation
import Testing
import TrackerCore
import TrackerSetup

/// The real command runs small scripts that stand for `opencode` and for the login shell.
@Suite struct OpencodeCommandTests {
  private let folder: TemporaryFolder
  private var root: String { folder.path }

  init() throws {
    folder = try TemporaryFolder()
    for name in ["own", "login", "config folder"] {
      try FileManager.default.createDirectory(atPath: "\(root)/\(name)", withIntermediateDirectories: false)
    }
  }

  @Test func argumentsReachTheProcessAsGiven() async throws {
    try script(
      "own/opencode",
      """
      [ "$1" = debug ] && echo "state      \(root)" && exit
      [ "$3" = /api/info ] && echo '{ "pid": 7 }' && exit
      for argument in "$@"; do echo "[$argument]"; done
      """)
    try Data(#"{ "url": "http://127.0.0.1:4096", "pid": 7 }"#.utf8).write(to: URL(filePath: "\(root)/service.json"))
    let given = ["api", "a value with spaces", #"it's "quoted""#, "", "$HOME; *", "location[directory]=/work/a b"]
    let output = try await command().run(given)
    #expect(output.exitCode == 0)
    let expected = given + ["--server", "http://127.0.0.1:4096"]
    #expect(output.stdout == Data(expected.map { "[\($0)]\n" }.joined().utf8))
    #expect(output.stderr.isEmpty)
  }

  @Test func theExitCodeAndBothOutputsAreGiven() async throws {
    try script("own/opencode", "echo out; echo problem >&2; exit 3")
    let output = try await command().run(["--version"])
    #expect(output == CommandOutput(exitCode: 3, stdout: Data("out\n".utf8), stderr: Data("problem\n".utf8)))
  }

  @Test func aLargeOutputIsGivenWhole() async throws {
    try script("own/opencode", "/bin/dd if=/dev/zero bs=65536 count=64 2>/dev/null")
    #expect(try await command().run(["--version"]).stdout.count == 64 * 65536)
  }

  @Test func aProgramLeftRunningDoesNotHoldTheAnswerBack() async throws {
    try script("own/opencode", "/bin/sleep 5 & echo done")
    let start = ContinuousClock.now
    #expect(try await command().run(["--version"]).stdout == Data("done\n".utf8))
    #expect(ContinuousClock.now - start < .seconds(4))
  }

  @Test func theEnvironmentIsPassedOn() async throws {
    try script("own/opencode", #"echo "$SAMPLE_VALUE|$PATH""#)
    let output = try await command(["SAMPLE_VALUE": "a b"]).run(["--version"])
    #expect(output.stdout == Data("a b|\(root)/own\n".utf8))
  }

  @Test func theOwnPathComesBeforeThatOfTheLoginShell() async throws {
    try script("own/opencode", "echo own")
    try script("login/opencode", "echo login")
    let shell = try loginShell(path: "\(root)/login")
    #expect(try await command(loginShell: shell).run(["--version"]).stdout == Data("own\n".utf8))
    try FileManager.default.removeItem(atPath: "\(root)/own/opencode")
    #expect(try await command(loginShell: shell).run(["--version"]).stdout == Data("login\n".utf8))
  }

  @Test func whatALoginShellPrintsFirstIsNotPartOfItsPath() async throws {
    try script("login/opencode", "echo login")
    let shell = try loginShell(path: "/nowhere:\(root)/login", greeting: "Welcome back")
    #expect(try await command(loginShell: shell).run(["--version"]).stdout == Data("login\n".utf8))
  }

  @Test func theExecutableIsSearchedOnce() async throws {
    let shell = try loginShell(path: "\(root)/login")
    let command = command(loginShell: shell)
    await #expect(throws: OpencodeError.notFound) { try await command.run(["--version"]) }
    try script("own/opencode", "echo own")
    await #expect(throws: OpencodeError.notFound) { try await command.run(["--version"]) }
  }

  @Test func aMissingExecutableIsNotFoundInEveryCall() async throws {
    try FileManager.default.createDirectory(atPath: "\(root)/own/opencode", withIntermediateDirectories: false)
    try Data("no program".utf8).write(to: URL(filePath: "\(root)/login/opencode"))
    let command = command(loginShell: try loginShell(path: "\(root)/login"))
    await #expect(throws: OpencodeError.notFound) { try await command.run(["--version"]) }
    await #expect(throws: OpencodeError.notFound) { try await command.version() }
    await #expect(throws: OpencodeError.notFound) { try await command.configDirectory() }
  }

  @Test func anExecutableThatIsGoneIsNotFound() async throws {
    try script("own/opencode", "echo own")
    let command = command()
    _ = try await command.run(["--version"])
    try FileManager.default.removeItem(atPath: "\(root)/own/opencode")
    await #expect(throws: OpencodeError.notFound) { try await command.run(["--version"]) }
  }

  @Test func aLoginShellThatFailsGivesNoPath() async throws {
    try script("login/opencode", "echo login")
    try script("shell", "echo \(root)/login; exit 1")
    await #expect(throws: OpencodeError.notFound) { try await command(loginShell: "\(root)/shell").run(["--version"]) }
    await #expect(throws: OpencodeError.notFound) {
      try await command(loginShell: "\(root)/missing").run(["--version"])
    }
  }

  @Test func theShellOfTheAccountCanBeRun() {
    #expect(FileManager.default.isExecutableFile(atPath: LoginShell.ofCurrentUser()))
  }

  // MARK: Commands that do not end

  @Test func aCommandHasThirtySeconds() {
    #expect(OpencodeCommand.timeLimit == .seconds(30))
  }

  @Test func aCommandThatDoesNotEndIsEndedAndTimedOut() async throws {
    try script("own/opencode", "echo $$ > \(root)/pid; exec /bin/sleep 10")
    await #expect(throws: OpencodeError.timedOut) { try await command(timeLimit: Self.short).run(["--version"]) }
    try expectEnded()
  }

  @Test func aCommandThatIgnoresTheFirstSignalIsEndedToo() async throws {
    try script("own/opencode", "trap '' TERM; echo $$ > \(root)/pid; exec /bin/sleep 10")
    await #expect(throws: OpencodeError.timedOut) { try await command(timeLimit: Self.short).configDirectory() }
    try expectEnded()
  }

  @Test func aProgramLeftRunningDoesNotHoldTheTimeLimitBack() async throws {
    try script("own/opencode", "trap '' TERM; /bin/sleep 10 & exec /bin/sleep 10")
    let start = ContinuousClock.now
    await #expect(throws: OpencodeError.timedOut) { try await command(timeLimit: Self.short).run(["--version"]) }
    #expect(ContinuousClock.now - start < .seconds(8))
  }

  @Test func aProgramLeftWritingDoesNotChangeTheAnswer() async throws {
    try script(
      "own/opencode",
      """
      echo first
      (count=0; while [ $count -lt 100000 ]; do echo noise; count=$((count + 1)); done) &
      """)
    for _ in 1...5 {
      let output = try await command().run(["--version"])
      #expect(output.stdout.starts(with: Data("first\n".utf8)))
    }
  }

  @Test func aLoginShellThatDoesNotEndGivesNoPath() async throws {
    try script("login/opencode", "echo login")
    try script("shell", "trap '' TERM; echo $$ > \(root)/pid; echo \(root)/login; exec /bin/sleep 10")
    let command = command(loginShell: "\(root)/shell", timeLimit: Self.short)
    await #expect(throws: OpencodeError.notFound) { try await command.run(["--version"]) }
    try expectEnded()
  }

  // MARK: What opencode prints

  @Test func theVersionIsTheNumberOpencodePrints() async throws {
    try script("own/opencode", #"[ "$*" = --version ] && echo "opencode v2.6.7""#)
    #expect(try await command().version() == "2.6.7")
  }

  @Test(arguments: ["", "opencode", "opencode v2", "Usage: opencode 2.6.7 [options]"])
  func anOutputWithoutAVersionIsUnexpected(output: String) async throws {
    try script("own/opencode", "echo '\(output)'")
    await #expect(throws: OpencodeError.unexpectedOutput) { try await command().version() }
  }

  @Test func theConfigurationFolderIsReadFromThePaths() async throws {
    try script(
      "own/opencode",
      """
      [ "$*" = "debug paths" ] || exit 1
      echo "home       \(root)"
      echo "config     \(root)/config folder"
      echo "state      \(root)/own"
      """)
    #expect(try await command().configDirectory() == "\(root)/config folder")
  }

  @Test(arguments: [
    "home       ROOT", "configuration ROOT/own", "config", "config     own", "config     ./own", "config     ~",
    "config     ROOT/missing", "config     ROOT/own/opencode",
  ])
  func anOutputWithoutAnExistingConfigurationFolderIsUnexpected(line: String) async throws {
    try script("own/opencode", "echo '\(line.replacing("ROOT", with: root))'")
    await #expect(throws: OpencodeError.unexpectedOutput) { try await command().configDirectory() }
  }

  @Test func outputThatIsNotTextIsUnexpected() async throws {
    try script("own/opencode", #"printf 'config     \377\n'"#)
    await #expect(throws: OpencodeError.unexpectedOutput) { try await command().configDirectory() }
  }

  @Test func aFailedCommandIsAnErrorWithWhatItSaid() async throws {
    try script("own/opencode", #"echo "config     \#(root)/own"; echo problem >&2; exit 4"#)
    let failure = OpencodeError.commandFailed(exitCode: 4, stderr: "problem\n")
    await #expect(throws: failure) { try await command().configDirectory() }
    await #expect(throws: failure) { try await command().version() }
  }

  // MARK: Scripts

  /// Long enough for a script to start on a busy computer.
  private static let short = Duration.seconds(1)

  private func command(
    _ variables: [String: String] = [:], loginShell: String = "/usr/bin/false",
    timeLimit: Duration = OpencodeCommand.timeLimit
  ) -> OpencodeCommand {
    let environment = variables.merging(["PATH": "\(root)/own"]) { given, _ in given }
    return OpencodeCommand(
      environment: environment, loginShell: loginShell, processExists: { $0 == 7 }, timeLimit: timeLimit)
  }

  /// The script wrote its process identifier to a file.
  private func expectEnded() throws {
    let text = try String(contentsOf: URL(filePath: "\(root)/pid"), encoding: .utf8)
    let processID = try #require(Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)))
    #expect(kill(processID, 0) == -1 && errno == ESRCH)
  }

  /// A shell that sets its `PATH` in its profile, so only as a login shell.
  private func loginShell(path: String, greeting: String = "") throws -> String {
    try script(
      "shell",
      """
      [ "$1" = -l ] && [ "$2" = -c ] || exit 1
      echo '\(greeting)'
      PATH='\(path)' exec /bin/sh -c "$3"
      """)
    return "\(root)/shell"
  }

  private func script(_ name: String, _ body: String) throws {
    try Data("#!/bin/sh\n\(body)\n".utf8).write(to: URL(filePath: "\(root)/\(name)"))
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: "\(root)/\(name)")
  }
}
