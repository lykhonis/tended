import Foundation
import Testing
import TrackerCore
import TrackerSetup

/// What opencode says about a whole plugin folder of this version.
@Suite struct PluginCheckTests {
  private let bench: SetupBench

  init() async throws {
    bench = try SetupBench()
    try await bench.install()
  }

  @Test func anActiveEntryIsInstalled() async throws {
    #expect(try await health(bench.answer("active")) == .installed)
    #expect(bench.waits.isEmpty)
  }

  @Test func theLocationIsAnEmptyFolderOfTheApp() async throws {
    _ = try await health(bench.answer("active"))
    let location = "location[directory]=\(bench.paths.checkLocation)"
    #expect(bench.opencode.calls == [["api", "plugin.list", "--param", location]])
    #expect(try bench.names(in: bench.paths.checkLocation).isEmpty)
  }

  @Test func anEntryThroughASymbolicLinkIsOurs() async throws {
    let link = "\(bench.root)/linked"
    try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: bench.plugins)
    let linked = "\(link)/\(bench.paths.pluginFolderName)"
    #expect(try await health(bench.answer("active", folder: linked)) == .installed)
  }

  @Test func aConfigurationFolderThroughASymbolicLinkIsTheSame() async throws {
    let link = "\(bench.root)/linked"
    try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: bench.config)
    bench.opencode.moveConfiguration(to: link)
    #expect(try await health(bench.answer("active")) == .installed)
  }

  @Test func anEntryWithAnotherPathDoesNotCount() async throws {
    #expect(try await health(bench.answer("other-only")) == .notLoaded)
    #expect(try await health(bench.answer("active", folder: "\(bench.plugins)/sample-notes")) == .notLoaded)
    #expect(try await health(bench.answer("active", folder: "\(bench.plugins)/missing")) == .notLoaded)
  }

  @Test func anEntryThatStaysFailedGivesItsLastError() async throws {
    let answers = try Array(repeating: failed("an old problem"), count: 5) + [failed("a new problem")]
    #expect(try await health(answers) == .loadFailed(message: "InstallFileError: The install file has a new problem"))
    #expect(bench.opencode.calls.count == 6)
    #expect(bench.waits == Array(repeating: .seconds(1), count: 5))
  }

  @Test(arguments: 1...5)
  func anEntryThatFailedBeforeItIsActiveIsInstalled(failures: Int) async throws {
    let answers = try Array(repeating: bench.answer("failed"), count: failures) + [bench.answer("active")]
    #expect(try await health(answers) == .installed)
    #expect(bench.opencode.calls.count == failures + 1)
  }

  @Test func anAnswerWithoutTheEntryStartsTheCountOfFailuresAgain() async throws {
    let failures = try Array(repeating: failed("an old problem"), count: 5)
    let answers = try failures + [bench.answer("without"), failed("a new problem")]
    #expect(try await health(answers) == .loadFailed(message: "InstallFileError: The install file has a new problem"))
    #expect(bench.opencode.calls.count == 12)
  }

  @Test func theLastOfTwentyAnswersDecides() async throws {
    let without = try Array(repeating: bench.answer("without"), count: 15)
    #expect(
      try await health(without + [failed("a sample problem")])
        == .loadFailed(message: "InstallFileError: The install file has a sample problem"))
    #expect(bench.opencode.calls.count == 20)

    let failures = try Array(repeating: bench.answer("failed"), count: 5)
    #expect(try await health(without + failures.dropLast() + [bench.answer("without")]) == .notLoaded)
    #expect(bench.opencode.calls.count == 40)
  }

  @Test func anEntryThatComesLaterIsFound() async throws {
    #expect(try await health(bench.answer("without"), bench.answer("active")) == .installed)
    #expect(bench.opencode.calls.count == 2)
    #expect(bench.waits == [.seconds(1)])
  }

  @Test func opencodeIsAskedTwentyTimesASecondApart() async throws {
    #expect(try await health(bench.answer("without")) == .notLoaded)
    #expect(bench.opencode.calls.count == 20)
    #expect(bench.waits == Array(repeating: .seconds(1), count: 19))
  }

  @Test func anEmptyListIsStillLoading() async throws {
    let empty = Self.output(#"{ "data": [] }"#)
    #expect(try await health(empty) == .loading)
    #expect(bench.opencode.calls.count == 20)
    let before = Array(repeating: empty, count: 19)
    #expect(try await health(before + [bench.answer("active")]) == .installed)
    #expect(try await health(before + [bench.answer("without")]) == .notLoaded)
  }

  @Test func anAnswerOfAnotherShapeIsUnexpected() async throws {
    let texts = ["", "opencode", "[]", "{}", #"{ "data": {} }"#, #"{ "data": [{}] }"#]
    let answers = try [bench.answer("wrong-shape")] + texts.map(Self.output)
    for answer in answers {
      await #expect(throws: OpencodeError.unexpectedOutput) { try await health(answer) }
    }
    #expect(bench.opencode.calls.count == answers.count)
  }

  @Test func aFailedCommandIsAnError() async throws {
    let answer = try CommandOutput(
      exitCode: 1, stdout: bench.answer("active").stdout, stderr: Data("no server\n".utf8))
    let failure = OpencodeError.commandFailed(exitCode: 1, stderr: "no server\n")
    await #expect(throws: failure) { try await health(answer) }
    #expect(bench.opencode.calls.count == 1)
  }

  @Test func aCommandThatCannotRunIsAnError() async throws {
    await #expect(throws: OpencodeError.notFound) { try await bench.installer().check() }
  }

  private func failed(_ problem: String) throws -> CommandOutput {
    let answer = try bench.answer("failed")
    let text = String(decoding: answer.stdout, as: UTF8.self)
    return Self.output(text.replacing("a sample problem", with: problem))
  }

  private func health(_ answers: CommandOutput...) async throws -> PluginHealth {
    try await health(answers)
  }

  private func health(_ answers: [CommandOutput]) async throws -> PluginHealth {
    bench.opencode.answer(answers)
    return try await bench.installer().check()
  }

  private static func output(_ text: String) -> CommandOutput {
    CommandOutput(exitCode: 0, stdout: Data(text.utf8), stderr: Data())
  }
}
