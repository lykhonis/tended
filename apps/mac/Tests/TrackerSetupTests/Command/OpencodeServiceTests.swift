import Foundation
import Testing
import TrackerCore
import TrackerSetup

/// The app never starts the background service of opencode. The script that stands for `opencode` writes down every
/// call, and starts a service where the real one would: for a command that needs one and names none.
@Suite struct OpencodeServiceTests {
  private static let url = "http://127.0.0.1:4096"
  private static let withoutService = ["--version", "debug paths"]

  private let bench: SetupBench
  private var root: String { bench.root }
  private var registration: String { "\(root)/state/service.json" }

  init() throws {
    bench = try SetupBench()
    try bench.write(
      "\(root)/bin/opencode",
      """
      #!/bin/sh
      echo "$*" >> '\(root)/calls'
      case "$*" in
        --version) echo 'opencode v2.6.7'; exit ;;
        'debug paths') echo 'config     \(bench.config)'; echo 'state      \(root)/state'; exit ;;
        *--server*) ;;
        *) echo started >> '\(root)/started'; exit 1 ;;
      esac
      [ -f '\(root)/running' ] || { echo 'Could not reach server' >&2; exit 1; }
      [ "$OPENCODE_PASSWORD" = sample-password ] || { echo 'rejected the password' >&2; exit 1; }
      case "$*" in
        'api get /api/info '*) echo '{ "version": "2.6.7", "pid": 7 }' ;;
        *plugin.list*) /bin/cat '\(root)/answer' ;;
        *) echo problem >&2; exit 3 ;;
      esac
      """)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: "\(root)/bin/opencode")
    try bench.answer("active").stdout.write(to: URL(filePath: "\(root)/answer"))
  }

  @Test func whileNoServiceRunsNothingThatCouldStartOneIsRun() async throws {
    let installer = bench.installer(opencode: command())
    #expect(try await installer.check() == .notInstalled)
    try await installer.install(installer.plan(skillBody: SetupBench.skillBody))
    #expect(try await installer.check() == .notAsked)
    #expect(try await installer.skillState(body: SetupBench.skillBody) == .installed)
    _ = try await installer.folder()
    try await installer.remove()
    _ = try await command().version()
    for arguments in [["api", "session.list"], ["session", "list"], ["serve"], ["service", "start"], []] {
      await #expect(throws: OpencodeError.notRunning) { try await command().run(arguments) }
    }
    #expect(Set(try calls()) == Set(Self.withoutService))
    #expect(!bench.exists("\(root)/started"))
  }

  @Test func aRegistrationThatADeadServiceLeftRunsNoCommand() async throws {
    try register()
    try bench.write("\(root)/running", "")
    let command = command { _ in false }
    await #expect(throws: OpencodeError.notRunning) { try await command.run(["api", "session.list"]) }
    #expect(try calls() == ["debug paths"])
  }

  @Test func aServiceThatEndedAfterTheLookIsNotStartedAgain() async throws {
    try register()
    let installer = bench.installer(opencode: command())
    try await installer.install(installer.plan())
    #expect(try await installer.check() == .notAsked)
    await #expect(throws: OpencodeError.notRunning) { try await command().run(["api", "session.list"]) }
    #expect(!bench.exists("\(root)/started"))
    #expect(try calls().allSatisfy { Self.withoutService.contains($0) || $0.hasSuffix("--server \(Self.url)") })
  }

  @Test func aRunningServiceIsAskedByItsAddress() async throws {
    try register()
    try bench.write("\(root)/running", "")
    let installer = bench.installer(opencode: command())
    try await installer.install(installer.plan())
    #expect(try await installer.check() == .installed)
    let location = "location[directory]=\(bench.paths.checkLocation)"
    #expect(try calls().last == "api plugin.list --param \(location) --server \(Self.url)")
    #expect(!bench.exists("\(root)/started"))
  }

  @Test func aLookAtTheFolderRunsNoCommand() async throws {
    try register()
    try bench.write("\(root)/running", "")
    let installer = bench.installer(opencode: command())
    #expect(try await installer.folderProblem() == nil)
    #expect(try await installer.check() == .notInstalled)
    #expect(try await installer.folderProblem() == .notInstalled)
    try await installer.install(installer.plan())
    let before = try calls()
    #expect(try await installer.folderProblem() == nil)
    try bench.write("\(bench.installed)/src/index.ts", "changed")
    #expect(try await installer.folderProblem() == .outdated)
    try FileManager.default.removeItem(atPath: "\(bench.installed)/install.json")
    #expect(try await installer.folderProblem() == .damaged)
    try FileManager.default.removeItem(atPath: bench.installed)
    #expect(try await installer.folderProblem() == .notInstalled)
    #expect(try calls() == before)
  }

  @Test func whatARunningServiceRefusesIsAFailure() async throws {
    try register()
    try bench.write("\(root)/running", "")
    let output = try await command().run(["api", "session.list"])
    #expect(output == CommandOutput(exitCode: 3, stdout: Data(), stderr: Data("problem\n".utf8)))
  }

  /// It answers every command with success.
  @Test func anotherProcessAtTheAddressIsNotTheService() async throws {
    try register(processID: 8)
    try bench.write("\(root)/running", "")
    let command = command()
    await #expect(throws: OpencodeError.notRunning) { try await command.run(["api", "plugin.list"]) }
    #expect(try calls() == ["debug paths", "api get /api/info --server \(Self.url)"])
    let installer = bench.installer(opencode: command)
    try await installer.install(installer.plan())
    #expect(try await installer.check() == .notAsked)
  }

  @Test func aServiceThatEndsDuringTheCommandDoesNotRun() async throws {
    try register()
    try bench.write("\(root)/running", "")
    let command = command { [root] _ in
      // The last command that ran is the one that was asked for.
      (try? String(contentsOfFile: "\(root)/calls", encoding: .utf8))?.contains("session.list") != true
    }
    await #expect(throws: OpencodeError.notRunning) { try await command.run(["api", "session.list"]) }
  }

  @Test(arguments: ["https://opencode.example:8443", "http://192.168.0.7:4096", "HTTP://[::1]:4096/"])
  func anAddressOfAnyHostIsAccepted(url: String) async throws {
    try register(url: url)
    #expect(try await command().serviceProcess() == 7)
  }

  @Test(arguments: [
    "", "127.0.0.1:4096", "--help", "/tmp/socket", "file:///tmp/socket", "ftp://127.0.0.1", "http://", "http:///path",
    "http://:4096", "http://a b", "unix://host/socket",
  ])
  func anotherAddressIsNotInTheKnownForm(url: String) async throws {
    try register(url: url)
    try await expectUnreadable(.notInKnownForm)
  }

  @Test(arguments: ["", "{", "{}", #"{ "url": "http://127.0.0.1:4096" }"#])
  func aRegistrationThatMakesNoSenseIsAFailure(content: String) async throws {
    try bench.write(registration, content)
    try await expectUnreadable(.notInKnownForm)
  }

  @Test func aRegistrationThatMayNotBeReadIsAFailure() async throws {
    try register()
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: registration)
    try await expectUnreadable(.mayNotBeRead)
    try FileManager.default.removeItem(atPath: registration)
    try FileManager.default.createDirectory(atPath: registration, withIntermediateDirectories: false)
    try await expectUnreadable(.mayNotBeRead)
  }

  /// The check fails, so the app claims nothing about the plugin and asks again.
  private func expectUnreadable(_ fault: RegistrationFault) async throws {
    let installer = bench.installer(opencode: command())
    if try await installer.skillState(body: SetupBench.skillBody) == .notInstalled {
      try await installer.install(installer.plan(skillBody: SetupBench.skillBody))
    }
    await #expect(throws: OpencodeError.unreadableRegistration(fault)) { try await installer.check() }
    await #expect(throws: OpencodeError.unreadableRegistration(fault)) {
      try await command().run(["api", "session.list"])
    }
    await #expect(throws: OpencodeError.unreadableRegistration(fault)) { try await command().serviceProcess() }
    #expect(Set(try calls()) == ["debug paths"])
  }

  @Test func theProcessOfTheServiceIsTheRegisteredOneWhileItLives() async throws {
    let command = command { $0 == 7 }
    #expect(try await command.serviceProcess() == nil)
    try register()
    #expect(try await command.serviceProcess() == 7)
    try register(processID: 8)
    #expect(try await command.serviceProcess() == nil)
    #expect(try calls() == ["debug paths"])
  }

  @Test func thePasswordIsInNoArgument() async throws {
    try register()
    try bench.write("\(root)/running", "")
    _ = try await command().run(["api", "session.list"])
    #expect(try calls().allSatisfy { !$0.contains("sample-password") })
  }

  private func command(processExists: @escaping @Sendable (Int32) -> Bool = { _ in true }) -> OpencodeCommand {
    OpencodeCommand(
      environment: ["PATH": "\(root)/bin"], loginShell: "/usr/bin/false", processExists: processExists)
  }

  private func register(processID: Int = 7, url: String = OpencodeServiceTests.url) throws {
    try bench.write(
      registration,
      #"{ "id": "a", "version": "2.6.7", "url": "\#(url)", "pid": \#(processID), "password": "sample-password" }"#)
  }

  private func calls() throws -> [String] {
    try String(contentsOfFile: "\(root)/calls", encoding: .utf8).split(separator: "\n").map(String.init)
  }
}
