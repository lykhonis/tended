import Foundation
import TrackerStore

/// A database file in a temporary folder of its own, removed with this value.
final class TemporaryDatabase {
  let path: String
  private let folder: URL

  init() throws {
    folder = FileManager.default.temporaryDirectory.appending(path: "tracker-store-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    path = folder.appending(path: "tracker.sqlite").path(percentEncoded: false)
  }

  deinit {
    try? FileManager.default.removeItem(at: folder)
  }

  func open() throws -> TrackerDatabase {
    try TrackerDatabase(path: path)
  }

  func bytes() throws -> Data {
    try Data(contentsOf: URL(filePath: path))
  }
}
