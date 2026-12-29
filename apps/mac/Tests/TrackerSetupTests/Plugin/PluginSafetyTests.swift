import Foundation
import System
import Testing
import TrackerCore
import TrackerSetup

/// What other programs, a loss of power or missing access can do to an operation.
@Suite struct PluginSafetyTests {
  enum Operation: CaseIterable { case install, remove }

  private let bench: SetupBench
  private var staging: String { bench.paths.staging }

  init() throws {
    bench = try SetupBench()
  }

  // MARK: A folder that is not ours and comes during the operation

  @Test(arguments: Operation.allCases)
  func aForeignFolderThatComesDuringTheOperationIsMovedBack(operation: Operation) async throws {
    try await bench.install()
    let files = ChangingFiles(onChange: { [bench, staging] change, moment in
      if change.name == "create \(staging)", moment == .after { try Self.putForeign(bench) }
    })
    await #expect(throws: InstallError.foreignFolder) { try await run(operation, files) }
    #expect(try bench.configuration().only(bench.installedName) == Self.foreign())
    #expect(try await bench.installer().check() == .foreignFolder)
  }

  @Test(arguments: Operation.allCases)
  func aForeignFolderThatCannotGoBackIsKeptForGood(operation: Operation) async throws {
    try await bench.install()
    let files = ChangingFiles(onChange: { [bench, staging] change, moment in
      if change.name == "create \(staging)", moment == .after { try Self.putForeign(bench) }
      // Another program is faster again.
      if change.name.hasSuffix(" to \(bench.installed)"), moment == .before { try bench.putFolder(["other.txt": ""]) }
    })
    let kept = try await keptPath { try await run(operation, files) }
    #expect(!kept.hasPrefix(staging))
    #expect(try Snapshot(kept) == Self.foreign())
    #expect(bench.exists("\(bench.installed)/other.txt"))

    try FileManager.default.removeItem(atPath: bench.installed)
    try await bench.install()
    try await bench.installer().remove()
    #expect(try Snapshot(kept) == Self.foreign())
  }

  @Test(arguments: Operation.allCases)
  func aForeignFolderThatCannotLeaveTheStagingFolderIsNotDeletedThere(operation: Operation) async throws {
    try await bench.install()
    let files = ChangingFiles(onChange: { [bench, staging] change, moment in
      if change.name == "create \(staging)", moment == .after { try Self.putForeign(bench) }
      if change.name.hasPrefix("move \(staging)/"), moment == .before { throw StopError() }
    })
    let kept = try await keptPath { try await run(operation, files) }
    #expect(try Snapshot(kept) == Self.foreign())
    await #expect(throws: InstallError.foreignFolder) { try await run(operation, SystemSetupFiles()) }
    #expect(try bench.configuration().only(bench.installedName) == Self.foreign())
  }

  /// The app can end between the move and the second look.
  @Test(arguments: Operation.allCases)
  func aForeignFolderLeftInTheStagingFolderIsNotDeletedThere(operation: Operation) async throws {
    try await bench.install()
    let files = ChangingFiles(onChange: { [bench, staging] change, moment in
      if change.name == "create \(staging)", moment == .after { try Self.putForeign(bench) }
      if change.name.hasPrefix("move \(bench.installed) "), moment == .after { throw StopError() }
    })
    await #expect(throws: StopError.self) { try await run(operation, files) }
    #expect(!bench.exists(bench.installed))
    try bench.putFolder(["package.json": SetupBench.manifest()])
    let kept = try await keptPath { try await run(operation, SystemSetupFiles()) }
    #expect(try Snapshot(kept) == Self.foreign())
    try await run(operation, SystemSetupFiles())
    #expect(try Snapshot(kept) == Self.foreign())
  }

  // MARK: Loss of power

  @Test func thePluginIsWrittenThroughBeforeItIsPutInPlace() async throws {
    let files = ChangingFiles()
    let installer = bench.installer(files: files)
    try await installer.install(installer.plan())
    let changes = files.changes
    let intoPlace = try #require(changes.firstIndex { $0.hasSuffix(" to \(bench.installed)") })
    let built = try #require(changes[intoPlace].split(separator: " to ").first?.dropFirst("move ".count))
    let created = changes[..<intoPlace].filter { $0.hasPrefix("create \(built)") }.map { $0.dropFirst("create ".count) }
    #expect(created.count == 7)
    for path in created {
      let synced = try #require(changes[..<intoPlace].lastIndex(of: "sync \(path)"), "\(path)")
      let filled = changes[..<intoPlace].lastIndex { $0.hasPrefix("create \(path)") }
      #expect(try synced > #require(filled), "\(path)")
    }
  }

  // MARK: A folder of ours that cannot be deleted as it is

  @Test(arguments: Operation.allCases, ["", "/src"])
  func ourFolderWithoutWriteAccessIsReplacedOrRemoved(operation: Operation, folder: String) async throws {
    let elsewhere = "\(bench.root)/elsewhere"
    try bench.write("\(elsewhere)/kept.txt", "kept")
    let whole = try await bench.installedWhole()
    try FileManager.default.createSymbolicLink(
      atPath: "\(bench.installed)/src/link", withDestinationPath: elsewhere)
    try Self.setPermissions(0o500, elsewhere)
    try Self.setPermissions(0o400, "\(bench.installed)/src/index.ts")
    try Self.setPermissions(0o500, "\(bench.installed)\(folder)")
    let linked = try Snapshot(bench.root).only("elsewhere")

    try await run(operation, SystemSetupFiles())
    #expect(try bench.configuration().only(bench.installedName) == (operation == .install ? whole : Snapshot.empty))
    #expect(try bench.names(in: staging).isEmpty)
    #expect(try Snapshot(bench.root).only("elsewhere") == linked)
    #expect(try FileManager.default.attributesOfItem(atPath: elsewhere)[.posixPermissions] as? Int == 0o500)
    try Self.setPermissions(0o700, elsewhere)
  }

  @Test(arguments: Operation.allCases)
  func whatCannotBeDeletedBlocksNoLaterOperation(operation: Operation) async throws {
    let whole = try await bench.installedWhole()
    try Self.setLocked(true, "\(bench.installed)/src/index.ts")
    await #expect(throws: CocoaError.self) { try await run(operation, SystemSetupFiles()) }
    #expect(!bench.exists(bench.installed))
    for _ in 1...2 {
      try await bench.install()
      #expect(try bench.configuration().only(bench.installedName) == whole)
      try await bench.installer().remove()
      #expect(!bench.exists(bench.installed))
    }
    for name in try FileManager.default.subpathsOfDirectory(atPath: staging) where name.hasSuffix("index.ts") {
      try Self.setLocked(false, "\(staging)/\(name)")
    }
    try await bench.install()
    #expect(try bench.names(in: staging).isEmpty)
  }

  // MARK: Steps

  private func run(_ operation: Operation, _ files: any SetupFiles) async throws {
    let installer = bench.installer(files: files)
    switch operation {
    case .install: try await installer.install(installer.plan())
    case .remove: try await installer.remove()
    }
  }

  private func keptPath(_ operation: () async throws -> Void) async throws -> String {
    do {
      try await operation()
    } catch InstallError.foreignFolderKept(let path) {
      return path
    }
    throw CocoaError(.featureUnsupported)
  }

  private static func putForeign(_ bench: SetupBench) throws {
    try bench.putFolder(["notes.txt": "kept"])
  }

  private static func foreign() throws -> Snapshot {
    let folder = try TemporaryFolder()
    try Data("kept".utf8).write(to: URL(filePath: "\(folder.path)/notes.txt"))
    return try Snapshot(folder.path)
  }

  private static func setPermissions(_ permissions: Int, _ path: String) throws {
    try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: path)
  }

  /// As with "Locked" in the Finder.
  private static func setLocked(_ isLocked: Bool, _ path: String) throws {
    try FileManager.default.setAttributes([.immutable: isLocked], ofItemAtPath: path)
  }
}
