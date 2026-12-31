import Foundation
import Testing
import TrackerCore
import TrackerStore
import TrackerTestSupport

@testable import TrackerDevTool

/// What the command does to the folders, and what it starts.
@Suite struct SampleDataTests {
  private let bench: SampleBench

  init() throws {
    bench = try SampleBench()
  }

  @Test(arguments: [[:], ["TRACKER_SANDBOX": "relative/folder"], ["TRACKER_SANDBOX": ""]])
  func outsideTheSeparateOpencodeNothingIsWritten(environment: [String: String]) throws {
    let (result, starts) = bench.run(environment: environment)
    #expect(result.exitCode == 2 && starts.isEmpty && !result.errorOutput.isEmpty)
    #expect(try bench.sandbox.entries().isEmpty)
  }

  @Test func aSandboxThatDoesNotExistIsRefusedAndNotMade() throws {
    let missing = "\(bench.sandbox.path)/missing"
    let (result, starts) = bench.run(environment: ["TRACKER_SANDBOX": missing])
    #expect(result.exitCode == 2 && starts.isEmpty)
    #expect(try bench.sandbox.entries().isEmpty)
  }

  @Test(arguments: ["app-support", "app-config"])
  func aFolderThatLeadsOutOfTheSeparateOpencodeIsRefused(name: String) throws {
    let outside = try TemporaryFolder(prefix: "tracker-dev-tool")
    try FileManager.default.createSymbolicLink(
      atPath: "\(bench.sandbox.path)/\(name)", withDestinationPath: outside.path)
    let (result, starts) = bench.run()
    #expect(result.exitCode == 2 && starts.isEmpty)
    #expect(try outside.entries().isEmpty)
    #expect(try bench.sandbox.entries() == [name])
  }

  @Test func aDatabaseThatIsALinkOutOfTheSeparateOpencodeIsRefused() throws {
    let outside = try TemporaryFolder(prefix: "tracker-dev-tool")
    let support = "\(bench.sandbox.path)/app-support"
    try FileManager.default.createDirectory(atPath: support, withIntermediateDirectories: false)
    try FileManager.default.createSymbolicLink(
      atPath: bench.database, withDestinationPath: "\(outside.path)/tracker.sqlite")
    #expect(bench.run().result.exitCode == 2)
    #expect(try outside.entries().isEmpty)
  }

  @Test(arguments: [[], ["--then"], ["open-app"], ["--now", "--then", "open-app"]])
  func withoutACommandToStartNothingIsWritten(arguments: [String]) throws {
    let (result, starts) = bench.run(arguments)
    #expect(result.exitCode == 64 && starts.isEmpty)
    #expect(try bench.sandbox.entries().isEmpty)
  }

  @Test func theCommandIsStartedOnceInTheSameEnvironmentAndItsStatusIsGiven() {
    let (result, starts) = bench.run(status: 23)
    #expect(starts == [.init(command: ["open-app", "--then", "debug"], environment: bench.environment)])
    #expect(result.exitCode == 23)
  }

  @Test func theFoldersAreForTheOwnerOnly() throws {
    bench.run()
    for folder in ["app-support", "app-config"] {
      let attributes = try FileManager.default.attributesOfItem(atPath: "\(bench.sandbox.path)/\(folder)")
      #expect(attributes[.posixPermissions] as? Int == 0o700)
    }
  }

  @Test func theFileHoldsTheStoredTextOfTheVersion() throws {
    bench.run()
    let store = ConfigStore(database: try TrackerDatabase(path: bench.database))
    let version = try #require(try store.configHistory().inForce)
    #expect(version.document.clients.map(\.id) == ["client-a", "client-b"])
    #expect(version.appliesFrom == "2026-01-08" && version.origin == .app)
    #expect(try Data(contentsOf: URL(filePath: bench.configuration)) == Data(store.configSource(version: 1).utf8))
    #expect(try store.configFileHash() == nil)
    #expect(try FileManager.default.contentsOfDirectory(atPath: "\(bench.sandbox.path)/app-config") == ["config.yaml"])
  }

  @Test func aSecondRunAtTheSameMomentStoresNothingNew() throws {
    bench.run()
    let first = try bench.stored()
    #expect(first.input.appRuns.count == 6 && first.input.corrections.count == 2)
    #expect(bench.run().result.exitCode == 0)
    #expect(try bench.stored() == first)
  }

  @Test func aLaterRunLeavesAnEditedFileAsItIs() throws {
    bench.run()
    let edited = try String(contentsOfFile: bench.configuration, encoding: .utf8) + "# checked by hand\n"
    try Data(edited.utf8).write(to: URL(filePath: bench.configuration))
    let versions = try bench.stored().input.config
    #expect(bench.run().result.exitCode == 0)
    #expect(try Data(contentsOf: URL(filePath: bench.configuration)) == Data(edited.utf8))
    #expect(try bench.stored().input.config == versions)
  }

  @Test func aFileThatIsMissingBesideAStoredVersionIsNotWritten() throws {
    bench.run()
    try FileManager.default.removeItem(atPath: bench.configuration)
    #expect(bench.run().result.exitCode == 0)
    #expect(!FileManager.default.fileExists(atPath: bench.configuration))
  }

  /// Each running time takes three writes, and the run before stopped after the first or the second.
  @Test(arguments: [0, 5], [false, true])
  func aRunningTimeThatWasStoredInPartIsCompleted(index: Int, hasLastSign: Bool) throws {
    let whole = SampleDays(now: SampleBench.now, timeZone: SampleBench.timeZone).appRuns
    let partial = try #require(whole.indices.contains(index) ? whole[index] : nil)
    try FileManager.default.createDirectory(
      atPath: "\(bench.sandbox.path)/app-support", withIntermediateDirectories: false)
    let runs = RunStore(database: try TrackerDatabase(path: bench.database))
    let id = try runs.startRun(at: partial.startedAt)
    if hasLastSign { try runs.runAlive(id: id, at: partial.lastAliveAt) }

    #expect(bench.run().result.exitCode == 0)
    let first = try bench.stored()
    #expect(whole.allSatisfy(first.input.appRuns.contains))
    let untouched = try SampleBench()
    untouched.run()
    #expect(try bench.calculate() == untouched.calculate())
    #expect(bench.run().result.exitCode == 0)
    #expect(try bench.stored() == first)
  }

  @Test func aFailureStartsNothing() throws {
    // A folder in the place of the database.
    try FileManager.default.createDirectory(atPath: bench.database, withIntermediateDirectories: true)
    let (result, starts) = bench.run()
    #expect(result.exitCode == 1 && starts.isEmpty && !result.errorOutput.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: bench.configuration))
  }

  @Test func withoutClientsStoresNoClientAndStartsTheCommandAsItIs() throws {
    let (result, starts) = bench.run(["--without-clients", "--then", "open-app", "--then", "debug"])
    #expect(result.exitCode == 0)
    #expect(starts == [.init(command: ["open-app", "--then", "debug"], environment: bench.environment)])
    let stored = try bench.stored()
    #expect(stored.input.appRuns.count == 6 && stored.input.corrections.isEmpty)
    #expect(!stored.observations.contains { $0.data.kind == .pinStarted || $0.data.kind == .pinEnded })
    let versions = ConfigStore(database: try TrackerDatabase(path: bench.database))
    #expect(try versions.configHistory().inForce == nil)
    #expect(!FileManager.default.fileExists(atPath: bench.configuration))
  }

  @Test func theOptionAfterThenBelongsToTheStartedCommand() throws {
    let (result, starts) = bench.run(["--then", "open-app", "--without-clients"])
    #expect(result.exitCode == 0)
    #expect(starts == [.init(command: ["open-app", "--without-clients"], environment: bench.environment)])
    #expect(try bench.stored().input.corrections.count == 2)
    let versions = ConfigStore(database: try TrackerDatabase(path: bench.database))
    #expect(try versions.configHistory().inForce != nil)
  }

  @Test(arguments: [["--without-clients"], ["--without-clients", "--then"]])
  func theOptionWithoutACommandToStartIsWrongUsage(arguments: [String]) throws {
    let (result, starts) = bench.run(arguments)
    #expect(result.exitCode == 64 && starts.isEmpty)
    #expect(try bench.sandbox.entries().isEmpty)
  }
}
