import Foundation
import System

extension SetupFiles {
  func parent(of path: String) -> String { (path as NSString).deletingLastPathComponent }

  /// The folders to create so that the path exists, each after the one it is in.
  func missingFolders(to path: String) throws -> [String] {
    guard try kind(of: path) == nil else { return [] }
    return try missingFolders(to: parent(of: path)) + [path]
  }

  func nearestExisting(to path: String) throws -> String {
    try missingFolders(to: path).first.map(parent) ?? path
  }

  func createMissingFolders(to path: String) throws {
    for folder in try missingFolders(to: path) {
      do {
        try createFolder(folder)
      } catch Errno.fileExists {
        // Another copy of the app may have made it in the meantime.
        guard try kind(of: folder) == .folder else { throw Errno.fileExists }
      }
    }
  }
}
