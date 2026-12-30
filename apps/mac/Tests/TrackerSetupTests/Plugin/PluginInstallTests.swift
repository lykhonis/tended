import Foundation
import Testing
import TrackerCore
import TrackerSetup

@Suite struct PluginInstallTests {
  private let bench: SetupBench

  init() throws {
    bench = try SetupBench()
  }

  @Test func thePlanNamesEveryFolderAndFileAndChangesNothing() async throws {
    let before = try bench.everything()
    let plan = try await bench.installer().plan()
    #expect(plan.pluginFolder == bench.installed)
    let support = bench.paths.applicationSupport
    #expect(
      plan.paths == [
        "\(bench.root)/home/Library", "\(bench.root)/home/Library/Application Support", support, "\(support)/staging",
        bench.lockFile,
        bench.installed, "\(bench.installed)/install.json", "\(bench.installed)/package.json",
        "\(bench.installed)/src", "\(bench.installed)/src/index.ts", "\(bench.installed)/src/views",
        "\(bench.installed)/src/views/view.ts",
      ])
    #expect(try bench.everything() == before)
  }

  @Test func theFolderIsNamedAlsoWhenItIsNotOurs() async throws {
    try bench.putFolder(["other.txt": "not ours"])
    #expect(try await bench.installer().folder() == bench.installed)
  }

  @Test func thePlanNamesAMissingFolderForPlugins() async throws {
    try FileManager.default.removeItem(atPath: bench.plugins)
    let plan = try await bench.installer().plan()
    #expect(plan.paths.contains(bench.plugins))
    try await bench.installer().install(plan)
    #expect(try bench.names(in: bench.plugins) == [bench.paths.pluginFolderName])
  }

  @Test func anInstallCreatesWhatThePlanNamesAndNothingElse() async throws {
    let before = try bench.everything()
    let plan = try await bench.installer().plan()
    try await bench.installer().install(plan)
    let created = try bench.everything().names.subtracting(before.names)
    #expect(Set(created.map { "\(bench.root)/\($0)" }) == Set(plan.paths))
  }

  @Test func anInstallAddsOnlyThePluginFolderAndRemoveTakesItAway() async throws {
    let before = try bench.configuration()
    try await bench.install()
    let after = try bench.configuration()
    #expect(after.leavingOut(bench.installedName) == before)
    #expect(after.only(bench.installedName).names.subtracting(["src", "src/views"]) == Self.installedFiles)
    try await bench.installer().remove()
    #expect(try bench.configuration() == before)
  }

  @Test func theInstalledPluginIsTheOneTheAppCarriesWithItsInstallFile() async throws {
    try await bench.install()
    for name in SetupBench.pluginFiles {
      let content = try Data(contentsOf: URL(filePath: "\(bench.installed)/\(name)"))
      #expect(try content == Data(contentsOf: URL(filePath: "\(bench.bundled)/\(name)")))
    }
    let content = try Data(contentsOf: URL(filePath: "\(bench.installed)/install.json"))
    let install = try JSONDecoder().decode([String: String].self, from: content)
    #expect(install == ["spoolDirectory": bench.paths.spool, "version": SetupBench.version])
  }

  @Test func everythingInstalledIsForTheOwnerOnly() async throws {
    try await bench.install()
    let installed = try bench.configuration().only(bench.installedName)
    for (name, entry) in installed.entries {
      #expect(entry.permissions == (entry.content == "folder" ? 0o700 : 0o600), "\(name)")
    }
    for folder in [bench.installed, bench.paths.applicationSupport, bench.paths.staging] {
      let permissions = try FileManager.default.attributesOfItem(atPath: folder)[.posixPermissions] as? Int
      #expect(permissions == 0o700, "\(folder)")
    }
  }

  @Test func anInstallOverOurFolderReplacesAllOfIt() async throws {
    try await bench.install()
    try bench.write("\(bench.installed)/src/old.ts", "")
    try bench.write("\(bench.installed)/install.json", SetupBench.installFile(version: "0.0.9"))
    #expect(try await bench.installer().check() == .outdated)
    #expect(bench.opencode.calls.isEmpty)
    try await bench.install()
    #expect(try Self.files(in: bench) == Self.installedFiles)
    bench.opencode.answer([try bench.answer("active")])
    #expect(try await bench.installer().check() == .installed)
  }

  @Test func anInstallCreatesNothingThatWasNotInThePlan() async throws {
    let plan = try await bench.installer().plan()
    try bench.write("\(bench.bundled)/src/new.ts", "")
    let before = try bench.everything()
    await #expect(throws: InstallError.planChanged) { try await bench.installer().install(plan) }
    #expect(try bench.everything() == before)
  }

  @Test func aPlanForAnotherConfigurationFolderIsRefused() async throws {
    let plan = try await bench.installer().plan()
    try bench.write("\(bench.root)/config/other/opencode.jsonc", "{}")
    bench.opencode.moveConfiguration(to: "\(bench.root)/config/other")
    let before = try bench.everything()
    await #expect(throws: InstallError.planChanged) { try await bench.installer().install(plan) }
    #expect(try bench.everything() == before)
  }

  @Test func aLinkInThePluginOfTheAppIsNotInstalled() async throws {
    let link = "\(bench.bundled)/src/link.ts"
    try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: "/etc/hosts")
    let before = try bench.everything()
    await #expect(throws: InstallError.unsupportedEntry(path: link)) { try await bench.installer().plan() }
    #expect(try bench.everything() == before)
  }

  @Test func removeDeletesTheEmptyCheckFolderAndNamesWhatStaysInOpencode() async throws {
    try await bench.install()
    bench.opencode.answer([try bench.answer("active")])
    _ = try await bench.installer().check()
    try #require(bench.exists(bench.paths.checkLocation))
    let removal = try await bench.installer().remove()
    #expect(
      removal
        == RemovalResult(
          projectLeftInOpencode: bench.paths.checkLocation, pluginRemoved: true, skillRemoved: false))
    #expect(try bench.names(in: bench.paths.applicationSupport) == ["installer.lock", "staging"])
    #expect(try await bench.installer().check() == .notInstalled)
  }

  @Test func removeLeavesACheckFolderThatIsNotEmpty() async throws {
    try await bench.install()
    try bench.write("\(bench.paths.checkLocation)/kept.txt", "kept")
    try await bench.installer().remove()
    #expect(!bench.exists(bench.installed))
    #expect(bench.exists("\(bench.paths.checkLocation)/kept.txt"))
  }

  @Test func removeWithNothingInstalledChangesNoConfiguration() async throws {
    let before = try bench.configuration()
    #expect(
      try await bench.installer().remove()
        == RemovalResult(
          projectLeftInOpencode: nil, pluginRemoved: false, skillRemoved: false))
    #expect(try bench.configuration() == before)
  }

  // MARK: One at a time

  @Test func twoInstallsStartedTogetherRunOneAfterTheOther() async throws {
    let files = ChangingFiles()
    let installer = bench.installer(files: files)
    let plan = try await installer.plan()
    async let first: Void = installer.install(plan)
    async let second: Void = installer.install(plan)
    _ = try await (first, second)
    let changes = files.changes
    let intoPlace = changes.indices.filter { changes[$0].hasSuffix("to \(bench.installed)") }
    let begins = changes.indices.filter { changes[$0] == "create \(bench.paths.staging)" }
    try #require(intoPlace.count == 2 && begins.count == 2)
    #expect(begins[0] < intoPlace[0] && intoPlace[0] < begins[1] && begins[1] < intoPlace[1])
    #expect(try Self.files(in: bench) == Self.installedFiles)
  }

  @Test(.timeLimit(.minutes(1))) func aRemoveWaitsForACheckThatIsAskingOpencode() async throws {
    try await bench.install()
    let opencode = SlowOpencode(bench.opencode)
    bench.opencode.answer([try bench.answer("active")])
    let installer = bench.installer(opencode: opencode)
    async let health = installer.check()
    await opencode.isAsked()
    async let removal = installer.remove()
    for _ in 0..<100 { await Task.yield() }
    #expect(bench.exists(bench.installed))
    opencode.goOn()
    #expect(try await health == .installed)
    _ = try await removal
    #expect(!bench.exists(bench.installed))
  }

  @Test func anOperationThatFailsLetsTheNextOneRun() async throws {
    let installer = bench.installer(files: ChangingFiles.stopping(at: 1, .before))
    let plan = try await installer.plan()
    await #expect(throws: StopError.self) { try await installer.install(plan) }
    try await installer.install(plan)
    #expect(try Self.files(in: bench) == Self.installedFiles)
  }

  private static let installedFiles = Set(SetupBench.pluginFiles + ["install.json"])

  private static func files(in bench: SetupBench) throws -> Set<String> {
    let entries = try bench.configuration().only(bench.installedName).entries
    return Set(entries.filter { $0.value.content != "folder" }.keys)
  }
}

/// Holds its first answer back until it is told to go on.
private final class SlowOpencode: OpencodeRunning {
  private let opencode: FakeOpencode
  private let asked = AsyncStream.makeStream(of: Void.self)
  private let released = AsyncStream.makeStream(of: Void.self)

  init(_ opencode: FakeOpencode) {
    self.opencode = opencode
  }

  func isAsked() async { for await _ in asked.stream { return } }
  func goOn() { released.continuation.finish() }

  func run(_ arguments: [String]) async throws -> CommandOutput {
    asked.continuation.yield()
    for await _ in released.stream {}
    return try await opencode.run(arguments)
  }

  func version() async throws -> String { try await opencode.version() }
  func configDirectory() async throws -> String { try await opencode.configDirectory() }
}
