import Foundation
import Synchronization
import Testing

@testable import TrackerConfig

/// With the real events of the system. They can come late, so each test waits for one that must come.
@Suite(.serialized) struct SystemConfigFilesChangesTests {
  private let root: TemporaryFolder
  private let files: SystemConfigFiles

  init() throws {
    root = try TemporaryFolder()
    files = SystemConfigFiles(folder: "\(root.path)/example", applicationSupport: "\(root.path)/support")
    try files.prepareFolder()
    _ = try files.replace(.config, with: Data("a".utf8), ifStill: nil)
  }

  private final class Names: Sendable {
    private let seen = Mutex<[Set<String>]>([])
    var all: [Set<String>] { seen.withLock { $0 } }
    func add(_ names: Set<String>) { seen.withLock { $0.append(names) } }
  }

  /// Everything that the folder reports from now on.
  private final class Changes: Sendable {
    private let names = Names()
    private let listening: Task<Void, Never>

    init(_ files: SystemConfigFiles) throws {
      let changes = try files.changes()
      listening = Task { [names] in for await touched in changes { names.add(touched) } }
    }

    deinit { listening.cancel() }

    /// Waits long, because a machine under load can take seconds.
    func wait(until isDone: ([Set<String>]) -> Bool) async throws -> [Set<String>] {
      let clock = ContinuousClock()
      let deadline = clock.now + .seconds(60)
      while !isDone(names.all), clock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
      return names.all
    }
  }

  private func expectConfigIsNamed(after work: () throws -> Void) async throws {
    let changes = try Changes(files)
    try work()
    let seen = try await changes.wait { $0.contains { $0.contains("config.yaml") } }
    #expect(seen.contains { $0.contains("config.yaml") }, "\(seen)")
  }

  @Test func aSaveInPlaceNamesTheFile() async throws {
    try await expectConfigIsNamed {
      let file = try FileHandle(forWritingTo: URL(filePath: files.paths.config))
      try file.seekToEnd()
      try file.write(contentsOf: Data("b".utf8))
      try file.close()
    }
  }

  @Test func aSaveThatReplacesTheFileNamesIt() async throws {
    try await expectConfigIsNamed {
      try root.write("b", to: "example/config.yaml~")
      rename("\(root.path)/example/config.yaml~", files.paths.config)
    }
  }

  @Test func aDeletionNamesTheFile() async throws {
    try await expectConfigIsNamed { unlink(files.paths.config) }
  }

  @Test func aWriteOfTheAppNamesTheFile() async throws {
    try await expectConfigIsNamed { _ = try files.replace(.config, with: Data("b".utf8), ifStill: nil) }
  }

  /// The write of the guide after it tells when everything of the status has come.
  @Test func aWriteOfTheStatusNamesOnlyItAndItsTemporaryFile() async throws {
    // What happened just before the watch begins can still be reported.
    let before = try Changes(files)
    _ = try files.replace(.schema, with: Data("a".utf8), ifStill: nil)
    _ = try await before.wait { $0.contains { $0.contains("config.schema.json") } }
    let changes = try Changes(files)
    _ = try files.replace(.status, with: Data("a".utf8), ifStill: nil)
    _ = try files.replace(.guide, with: Data("a".utf8), ifStill: nil)
    let seen = try await changes.wait { $0.contains { $0.contains("README.md") } }
    let names = seen.reduce(into: Set<String>()) { $0.formUnion($1) }
    #expect(names.isSuperset(of: ["status.yaml", "README.md"]))
    #expect(!names.contains("config.yaml"), "\(seen)")
    let known: [ConfigFile] = [.status, .guide, .schema]
    #expect(names.isSubset(of: known.flatMap { [$0.rawValue, SystemConfigFiles.temporaryName(of: $0)] }), "\(seen)")
  }

  @Test func aFileOfTheSameNameInAFolderBelowIsAnotherEntry() async throws {
    let changes = try Changes(files)
    try FileManager.default.createDirectory(atPath: "\(root.path)/example/old", withIntermediateDirectories: true)
    try root.write("b", to: "example/old/config.yaml")
    let seen = try await changes.wait { $0.contains { $0.contains("old/config.yaml") } }
    #expect(seen.contains { $0.contains("old/config.yaml") }, "\(seen)")
  }

  @Test func aFolderThatIsNotThereCannotBeWatched() throws {
    let missing = SystemConfigFiles(folder: "\(root.path)/missing", applicationSupport: "\(root.path)/support")
    #expect(throws: ConfigFolderError.notWatched(path: "\(root.path)/missing")) { try missing.changes() }
  }
}
