import Foundation
import Testing
import TrackerFiles

/// With the real events of the system. They can come late, so each test waits for one that must come.
@Suite(.serialized) struct FolderEventsTests {
  private let root: URL

  /// Without links on the way, as in the home folder.
  init() throws {
    let temporary = try #require(realpath(FileManager.default.temporaryDirectory.path, nil))
    defer { free(temporary) }
    root = URL(filePath: String(cString: temporary)).appending(path: "tracker-files-\(UUID().uuidString)")
  }

  /// The first change that fits, of those that follow from the work.
  private func change(
    of folder: String, after work: () throws -> Void, where fits: (FolderEvent) -> Bool
  ) async throws -> FolderEvent? {
    let changes = try FolderEvents(folder: folder).stream { $1.yield($0) }
    try work()
    return await changes.first { fits($0) }
  }

  @Test(.timeLimit(.minutes(1))) func aFolderBehindALinkGivesTheNamesOfItsEntries() async throws {
    let folder = root.appending(path: "folder")
    let link = root.appending(path: "link")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
    let change = try await change(
      of: link.path, after: { try Data("a".utf8).write(to: folder.appending(path: "file")) },
      where: { $0.names.contains("file") })
    #expect(change != nil)
  }

  /// The folder itself has no name in it.
  @Test(.timeLimit(.minutes(1))) func aFolderThatComesLaterIsWatched() async throws {
    let folder = root.appending(path: "later")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let change = try await change(
      of: folder.path,
      after: { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false) },
      where: \.hasUnnamed)
    #expect(change != nil)
  }
}
