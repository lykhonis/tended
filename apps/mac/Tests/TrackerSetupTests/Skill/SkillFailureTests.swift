import Foundation
import System
import Testing
import TrackerCore
import TrackerSetup

/// An operation that stops at any step leaves of each of the two folders none or a whole one, and the next one goes on.
@Suite struct SkillFailureTests {
  enum Start: CaseIterable { case nothing, plugin, outdated, damaged }
  enum Operation: CaseIterable { case install, installWithoutSkill, remove }

  private static let oldBody = "old\n"

  @Test(arguments: Start.allCases, [ChangingFiles.Moment.before, .after])
  func anInstallThatStopsAtAnyStepLeavesNoPart(start: Start, moment: ChangingFiles.Moment) async throws {
    let done = try await configurationAfterInstall()
    var hadPluginOnly = false
    try await stopAtEveryStep(moment, fewest: 7) { bench, files in
      try await prepare(bench, start)
      let before = try bench.configuration()
      let installer = bench.installer(files: files)
      let plan = try await installer.plan(skillBody: SetupBench.skillBody)
      let didStop = await stops { try await installer.install(plan) }
      let after = try bench.configuration()
      expectWholeOrNothing(after, before: before, done: done, bench, "after \(files.changes)")
      let isSkillDone = after.only(bench.skillName).names == done.only(bench.skillName).names
      if didStop, start == .nothing, bench.exists(bench.installed), !isSkillDone { hadPluginOnly = true }
      if didStop { try await bench.installWithSkill() }
      #expect(try Self.content(bench.configuration()) == Self.content(done))
      #expect(try bench.names(in: bench.paths.staging).isEmpty)
    }
    if start == .nothing { #expect(hadPluginOnly) }
  }

  @Test(arguments: [Start.outdated, .damaged], [ChangingFiles.Moment.before, .after])
  func aRemoveThatStopsAtAnyStepLeavesNoPart(start: Start, moment: ChangingFiles.Moment) async throws {
    try await stopAtEveryStep(moment, fewest: 7) { bench, files in
      try await prepare(bench, start)
      let before = try bench.configuration()
      let didStop = await stops { _ = try await bench.installer(files: files).remove() }
      let after = try bench.configuration()
      expectWholeOrNothing(after, before: before, done: before, bench, "after \(files.changes)")
      // The plugin goes first.
      #expect(bench.exists(bench.skill) || !bench.exists(bench.installed))
      if didStop { try await bench.installer().remove() }
      #expect(try bench.configuration() == before.leavingOut(bench.installedName).leavingOut(bench.skillName))
      #expect(try bench.names(in: bench.paths.staging).isEmpty)
    }
  }

  // MARK: Steps

  @Test func bothFoldersAreBuiltAndWrittenThroughBeforeTheConfigurationChanges() async throws {
    let bench = try SetupBench()
    let files = ChangingFiles()
    let installer = bench.installer(files: files)
    try await installer.install(installer.plan(skillBody: SetupBench.skillBody))
    let changes = files.changes
    let first = try #require(changes.firstIndex { $0.contains(bench.config) })
    #expect(changes[..<first].contains { $0.hasPrefix("sync ") && $0.hasSuffix("/SKILL.md") })
    let inPlace = changes[first...]
    #expect(inPlace.count == 3)
    #expect(inPlace.first?.hasSuffix(" to \(bench.installed)") == true)
    #expect(inPlace.dropFirst().first == "create \(bench.skills)")
    let last = try #require(inPlace.last)
    #expect(last.hasSuffix(" to \(bench.skill)"))
    let built = try #require(last.split(separator: " to ").first?.dropFirst("move ".count))
    for path in [built, "\(built)/SKILL.md", "\(built)/install.json"] {
      let synced = try #require(changes[..<first].lastIndex(of: "sync \(path)"), "\(path)")
      let filled = changes[..<first].lastIndex { $0.hasPrefix("create \(path)") }
      #expect(try synced > #require(filled), "\(path)")
    }
  }

  // MARK: A skill that cannot be changed

  @Test func anInstallIsRefusedAsAWholeWhenTheSkillsFolderIsOnAnotherVolume() async throws {
    let bench = try SetupBench()
    let plan = try await bench.installer().plan(skillBody: SetupBench.skillBody)
    try await bench.installWithSkill()
    let before = try bench.everything()
    let files = Self.skillsOnAnotherVolume(bench)
    let installer = bench.installer(files: files)
    await #expect(throws: InstallError.otherVolume) { try await installer.plan(skillBody: SetupBench.skillBody) }
    await #expect(throws: InstallError.otherVolume) { try await installer.install(plan) }
    #expect(files.changes.isEmpty)
    #expect(try bench.everything() == before)
  }

  @Test func anInstallFollowsNoLinkOutOfTheSeparateOpencode() async throws {
    let bench = try SetupBench()
    try await bench.installWithSkill()
    try Self.linkSkillsOutside(bench)
    let before = try bench.everything()
    await #expect(throws: InstallError.outsideSandbox) {
      try await bench.installer(environment: Self.onlyConfig(bench)).plan(skillBody: SetupBench.skillBody)
    }
    #expect(try bench.everything() == before)
  }

  @Test func aRemovalTakesThePluginAwayBeforeItReportsAnotherVolume() async throws {
    let bench = try SetupBench()
    try await bench.installWithSkill()
    let installer = bench.installer(files: Self.skillsOnAnotherVolume(bench))
    try await expectOnlyThePluginIsRemoved(bench, installer, .otherVolume)
  }

  @Test func aRemovalTakesThePluginAwayBeforeItReportsALinkOutOfTheSeparateOpencode() async throws {
    let bench = try SetupBench()
    try await bench.installWithSkill()
    try Self.linkSkillsOutside(bench)
    try await expectOnlyThePluginIsRemoved(bench, bench.installer(environment: Self.onlyConfig(bench)), .outsideSandbox)
    #expect(try bench.names(in: "\(Self.outside(bench))/tended-dev") == ["SKILL.md", "install.json"])
  }

  @Test func aRemovalTakesThePluginAwayBeforeItReportsAnUnreadableSkillsFolder() async throws {
    let bench = try SetupBench()
    try await bench.installWithSkill()
    try FileManager.default.createDirectory(atPath: bench.paths.checkLocation, withIntermediateDirectories: false)
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: bench.skills)
    await #expect(throws: Errno.permissionDenied) { try await bench.installer().remove() }
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: bench.skills)
    #expect(!bench.exists(bench.installed))
    #expect(!bench.exists(bench.paths.checkLocation))
    #expect(try bench.names(in: bench.skill) == ["SKILL.md", "install.json"])
  }

  /// Emptying the staging folder must not delete what could not leave it.
  @Test func aRemovalTakesThePluginAwayWhenAForeignSkillCannotLeaveTheStagingFolder() async throws {
    let bench = try SetupBench()
    try await bench.install()
    let left = try Self.leaveForeignSkill(in: bench)
    let files = ChangingFiles(onChange: { change, moment in
      if change.name.hasPrefix("move \(left) "), moment == .before { throw StopError() }
    })
    #expect(try await keptPath { try await run(.remove, bench, files) } == left)
    #expect(!bench.exists(bench.installed))
    #expect(try bench.names(in: left) == ["notes.txt"])
  }

  private func expectOnlyThePluginIsRemoved(
    _ bench: SetupBench, _ installer: PluginInstaller, _ error: InstallError
  ) async throws {
    let before = try bench.configuration()
    await #expect(throws: error) { try await installer.remove() }
    #expect(!bench.exists(bench.installed))
    #expect(try bench.configuration() == before.leavingOut(bench.installedName))
  }

  // MARK: A folder that is not ours and comes during the operation

  @Test(arguments: [Operation.install, .remove])
  func aForeignSkillThatComesDuringTheOperationIsMovedBack(operation: Operation) async throws {
    let bench = try SetupBench()
    try await bench.installWithSkill()
    let files = ChangingFiles(onChange: { change, moment in
      if change.name.hasPrefix("move \(bench.skill) "), moment == .before { try Self.putForeign(bench) }
    })
    await #expect(throws: InstallError.foreignFolder) { try await run(operation, bench, files) }
    #expect(try bench.names(in: bench.skill) == ["notes.txt"])
    #expect(bench.exists(bench.installed) == (operation == .install))
  }

  /// The app can end between the move and the second look. No later operation deletes the folder, whatever it is for.
  @Test(arguments: Operation.allCases)
  func aForeignSkillLeftInTheStagingFolderIsNotDeletedThere(next: Operation) async throws {
    let bench = try SetupBench()
    try await bench.installWithSkill()
    let files = ChangingFiles(onChange: { change, moment in
      if change.name.hasPrefix("move \(bench.skill) "), moment == .before { try Self.putForeign(bench) }
      if change.name.hasPrefix("move \(bench.skill) "), moment == .after { throw StopError() }
    })
    await #expect(throws: StopError.self) { try await run(.remove, bench, files) }
    try #require(!bench.exists(bench.skill))
    await #expect(throws: InstallError.foreignFolder) { try await run(next, bench, SystemSetupFiles()) }
    #expect(try bench.names(in: bench.skill) == ["notes.txt"])
    try await run(next, bench, SystemSetupFiles())
    #expect(try bench.names(in: bench.skill) == ["notes.txt"])
  }

  @Test(arguments: [Operation.installWithoutSkill, .remove])
  func aForeignSkillIsNotGivenBackOutsideTheSeparateOpencode(next: Operation) async throws {
    let bench = try SetupBench()
    try await bench.installWithSkill()
    let left = try Self.leaveForeignSkill(in: bench)
    try Self.linkSkillsOutside(bench)
    try FileManager.default.removeItem(atPath: "\(Self.outside(bench))/tended-dev")
    let environment = Self.onlyConfig(bench)

    let kept = try await keptPath { try await run(next, bench, SystemSetupFiles(), environment) }
    #expect(kept.hasPrefix("\(bench.paths.applicationSupport)/kept-"))
    #expect(!bench.exists(left))
    try await run(next, bench, SystemSetupFiles(), environment)
    #expect(try bench.names(in: kept) == ["notes.txt"])
    #expect(try bench.names(in: Self.outside(bench)).isEmpty)
  }

  @Test(arguments: Operation.allCases)
  func aForeignPluginDoesNotDelayTheReturnOfAForeignSkill(next: Operation) async throws {
    let bench = try SetupBench()
    try await bench.installWithSkill()
    let plan = try await bench.installer().plan(skillBody: next == .install ? SetupBench.skillBody : nil)
    try FileManager.default.removeItem(atPath: bench.skill)
    _ = try Self.leaveForeignSkill(in: bench)
    try bench.putFolder(["other.txt": "kept"])
    await #expect(throws: InstallError.foreignFolder) {
      if next == .remove { try await bench.installer().remove() } else { try await bench.installer().install(plan) }
    }
    #expect(try bench.names(in: bench.skill) == ["notes.txt"])
    #expect(try bench.names(in: bench.installed) == ["other.txt"])
  }

  @Test(arguments: [Operation.install, .remove])
  func ourSkillWithoutWriteAccessIsReplacedOrRemoved(operation: Operation) async throws {
    let bench = try SetupBench()
    try await bench.installWithSkill()
    let whole = try bench.configuration().only(bench.skillName)
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: bench.skill)
    try await run(operation, bench, SystemSetupFiles())
    #expect(try bench.configuration().only(bench.skillName) == (operation == .install ? whole : .empty))
  }

  // MARK: Parts of the tests

  private func run(
    _ operation: Operation, _ bench: SetupBench, _ files: any SetupFiles, _ environment: [String: String]? = nil
  ) async throws {
    let installer = bench.installer(files: files, environment: environment)
    switch operation {
    case .install: try await installer.install(installer.plan(skillBody: SetupBench.skillBody))
    case .installWithoutSkill: try await installer.install(installer.plan())
    case .remove: try await installer.remove()
    }
  }

  private static func putForeign(_ bench: SetupBench) throws {
    try bench.putFolder(["notes.txt": "kept"], at: bench.skill)
  }

  /// As when the app ended between the move and the second look. Gives the path in the staging folder.
  private static func leaveForeignSkill(in bench: SetupBench) throws -> String {
    let left = "\(bench.paths.staging)/unjudged-skill"
    try bench.write("\(left)/notes.txt", "kept")
    return left
  }

  private static func outside(_ bench: SetupBench) -> String { "\(bench.root)/elsewhere" }

  private static func linkSkillsOutside(_ bench: SetupBench) throws {
    try FileManager.default.moveItem(atPath: bench.skills, toPath: outside(bench))
    try FileManager.default.createSymbolicLink(atPath: bench.skills, withDestinationPath: outside(bench))
  }

  /// The separate opencode is only the configuration of the bench.
  private static func onlyConfig(_ bench: SetupBench) -> [String: String] {
    ["TRACKER_SANDBOX": "\(bench.root)/config"]
  }

  private static func skillsOnAnotherVolume(_ bench: SetupBench) -> ChangingFiles {
    ChangingFiles(volumes: { [skills = bench.skills] in $0.hasPrefix(skills) ? 2 : 1 })
  }

  private func prepare(_ bench: SetupBench, _ start: Start) async throws {
    switch start {
    case .nothing: break
    case .plugin: try await bench.install()
    case .outdated: try await bench.installWithSkill(Self.oldBody)
    case .damaged:
      try await bench.installWithSkill(Self.oldBody)
      try FileManager.default.removeItem(atPath: "\(bench.skill)/install.json")
    }
  }

  private func configurationAfterInstall() async throws -> Snapshot {
    let bench = try SetupBench()
    try await bench.installWithSkill()
    return try bench.configuration()
  }

  /// Without the install file of the plugin, which names the folder of its own bench.
  private static func content(_ snapshot: Snapshot) -> Snapshot {
    snapshot.leavingOut("plugins/tended-dev/install.json")
  }

  private func expectWholeOrNothing(
    _ after: Snapshot, before: Snapshot, done: Snapshot, _ bench: SetupBench, _ steps: Comment
  ) {
    let folders = [bench.installedName, bench.skillName]
    for folder in folders {
      let found = Self.content(after).only(folder)
      let isWhole = found == Self.content(done).only(folder) || found == Self.content(before).only(folder)
      let names = after.only(folder).names
      let hasEveryFile = names == done.only(folder).names || names == before.only(folder).names
      #expect(after.entries[folder] == nil || isWhole && hasEveryFile, steps)
    }
    let others = { (snapshot: Snapshot) in
      folders.reduce(snapshot) { $0.leavingOut($1) }.entries.filter { $0.key != "skills" }
    }
    #expect(others(after) == others(before), steps)
  }
}
