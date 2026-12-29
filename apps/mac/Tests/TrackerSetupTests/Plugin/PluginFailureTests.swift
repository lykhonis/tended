import Foundation
import System
import Testing
import TrackerCore
import TrackerSetup

/// An operation that stops at any step leaves no plugin folder or a whole one, and the next operation goes on. An
/// operation goes on by itself when only what an earlier one left cannot be deleted.
@Suite struct PluginFailureTests {
  enum Start: CaseIterable { case nothing, whole, damaged }

  @Test(arguments: Start.allCases, [ChangingFiles.Moment.before, .after])
  func anInstallThatStopsAtAnyStepLeavesNoPart(start: Start, moment: ChangingFiles.Moment) async throws {
    try await stopAtEveryStep(moment) { bench, files in
      let whole = try await prepare(bench, start)
      let before = try bench.configuration()
      let installer = bench.installer(files: files)
      let plan = try await installer.plan()
      let didStop = await stops { try await installer.install(plan) }
      let after = try bench.configuration()
      #expect(after.leavingOut(bench.installedName) == before.leavingOut(bench.installedName))
      #expect(
        !bench.exists(bench.installed) || after.only(bench.installedName) == whole || after == before,
        "after \(files.changes)")
      if didStop { try await bench.install() }
      #expect(try bench.configuration().only(bench.installedName) == whole)
      #expect(try bench.names(in: bench.paths.staging).isEmpty)
    }
  }

  @Test(arguments: [Start.whole, .damaged], [ChangingFiles.Moment.before, .after])
  func aRemoveThatStopsAtAnyStepLeavesNoPart(start: Start, moment: ChangingFiles.Moment) async throws {
    try await stopAtEveryStep(moment) { bench, files in
      _ = try await prepare(bench, start)
      let before = try bench.configuration()
      let didStop = await stops { _ = try await bench.installer(files: files).remove() }
      #expect(try !bench.exists(bench.installed) || bench.configuration() == before, "after \(files.changes)")
      if didStop {
        try await bench.installer().remove()
        #expect(try bench.names(in: bench.paths.applicationSupport) == ["installer.lock", "staging"])
        #expect(try bench.names(in: bench.paths.staging).isEmpty)
      }
      #expect(try bench.configuration() == before.leavingOut(bench.installedName))
    }
  }

  // MARK: Staging

  @Test func thePluginIsBuiltOnlyInTheStagingFolder() async throws {
    let bench = try SetupBench()
    try await bench.install()
    let files = ChangingFiles()
    let installer = bench.installer(files: files)
    try await installer.install(installer.plan())
    let inPlace = files.changes.filter { $0.contains(bench.config) }
    try #require(inPlace.count == 2)
    #expect(inPlace[0].hasPrefix("move \(bench.installed) to \(bench.paths.staging)/"))
    #expect(inPlace[1].hasPrefix("move \(bench.paths.staging)/"))
    #expect(inPlace[1].hasSuffix(" to \(bench.installed)"))
    #expect(files.changes.allSatisfy { $0.contains(bench.paths.staging) })
    #expect(try bench.names(in: bench.paths.staging).isEmpty)
  }

  @Test func whatIsLeftInTheStagingFolderIsGoneWhenTheNextOperationBegins() async throws {
    let bench = try SetupBench()
    let left = "\(bench.paths.staging)/left/file.ts"
    for operation in 1...2 {
      try bench.write(left, "")
      let files = ChangingFiles.stopping(at: 2, .after)
      let installer = bench.installer(files: files)
      let didStop = await stops {
        if operation == 1 { try await installer.install(installer.plan()) } else { _ = try await installer.remove() }
      }
      #expect(!bench.exists(left))
      #expect(didStop)
    }
  }

  @Test func aStagingFolderThatIsALinkIsReplacedAndItsTargetIsKept() async throws {
    let bench = try SetupBench()
    try bench.write("\(bench.root)/elsewhere/kept.txt", "kept")
    try FileManager.default.createDirectory(
      atPath: bench.paths.applicationSupport, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
      atPath: bench.paths.staging, withDestinationPath: "\(bench.root)/elsewhere")
    try await bench.install()
    #expect(bench.exists("\(bench.root)/elsewhere/kept.txt"))
    #expect(try bench.names(in: "\(bench.root)/elsewhere") == ["kept.txt"])
    #expect(try bench.names(in: bench.paths.staging).isEmpty)
  }

  @Test(arguments: [false, true])
  func anotherVolumeIsRefusedAndNothingChanges(isInstalled: Bool) async throws {
    let bench = try SetupBench()
    let plan = try await bench.installer().plan()
    if isInstalled { try await bench.install() }
    let before = try bench.everything()
    let files = ChangingFiles(volumes: { [config = bench.config] in $0.hasPrefix(config) ? 2 : 1 })
    let installer = bench.installer(files: files)
    await #expect(throws: InstallError.otherVolume) { try await installer.plan() }
    await #expect(throws: InstallError.otherVolume) { try await installer.install(plan) }
    await #expect(throws: InstallError.otherVolume) { try await installer.remove() }
    #expect(files.changes.isEmpty)
    #expect(try bench.everything() == before)
  }

  @Test func aMoveTheSystemRefusesForItsVolumeIsTheSameError() async throws {
    let bench = try SetupBench()
    try await bench.install()
    let before = try bench.configuration()
    // The third change of a removal is the move, after the staging folder is made new.
    let files = ChangingFiles(onChange: { change, _ in if change.number == 3 { throw Errno.improperLink } })
    await #expect(throws: InstallError.otherVolume) { try await bench.installer(files: files).remove() }
    try #require(files.changes.last?.hasPrefix("move ") == true)
    #expect(try bench.configuration() == before)
  }

  // MARK: Steps

  private func stopAtEveryStep(
    _ moment: ChangingFiles.Moment, _ attempt: (SetupBench, ChangingFiles) async throws -> Void
  ) async throws {
    var step = 1
    while true {
      let files = ChangingFiles.stopping(at: step, moment)
      try await attempt(SetupBench(), files)
      if files.changes.count < step { break }
      step += 1
      try #require(step < 100, "the operation never ends")
    }
    #expect(step > 4, "the operation has fewer steps than it needs")
  }

  /// Gives what the plugin folder holds when it is whole.
  private func prepare(_ bench: SetupBench, _ start: Start) async throws -> Snapshot {
    let files = FileManager.default
    let whole = try await bench.installedWhole()
    switch start {
    case .nothing:
      try files.removeItem(atPath: bench.installed)
      try files.removeItem(atPath: "\(bench.root)/home/Library")
    case .damaged:
      try files.removeItem(atPath: "\(bench.installed)/install.json")
    case .whole: break
    }
    if start != .nothing {
      try files.createDirectory(atPath: bench.paths.checkLocation, withIntermediateDirectories: false)
    }
    return whole
  }

  private func stops(_ operation: () async throws -> Void) async -> Bool {
    do {
      try await operation()
      return false
    } catch is StopError {
      return true
    } catch {
      Issue.record(error)
      return false
    }
  }
}
