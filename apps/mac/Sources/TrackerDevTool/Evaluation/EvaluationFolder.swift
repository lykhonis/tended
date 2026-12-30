import Foundation
import TrackerSetup

/// The folder of one evaluation, with the titles and paths of the real history in its database. It is for the current
/// user only. Its lock is held as long as the process lives, so the next evaluation can tell whether it is still used.
struct EvaluationFolder {
  /// Another evaluation took this folder for one that a dead process had left.
  private struct Lost: Error {}

  let path: String
  private let lock: FileLock

  /// They have a folder of their own, because the one for temporary files can hold too much to be searched.
  private static func parent() throws -> String {
    guard let temporary = StoragePlace.temporaryFolder() else { throw RefusedDatabase() }
    return URL(filePath: temporary).appending(path: "history-evaluation").path(percentEncoded: false)
  }

  private static func lockFile(of folder: String) -> String { "\(folder)/lock" }

  static func create() throws -> EvaluationFolder {
    let path = "\(try parent())/\(UUID().uuidString)"
    try FileManager.default.createDirectory(
      atPath: path, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let files = SystemSetupFiles()
    guard let lock = try files.lock(lockFile(of: path)), try files.kind(of: lockFile(of: path)) != nil else {
      throw Lost()
    }
    return EvaluationFolder(path: path, lock: lock)
  }

  /// Removes what evaluations have left that could not do it themselves. Gives the folders that are still there.
  static func removeDead() throws -> [String] {
    let files = SystemSetupFiles()
    let parent = try parent()
    guard try files.kind(of: parent) == .folder else { return [] }
    return try FileManager.default.contentsOfDirectory(atPath: parent).map { "\(parent)/\($0)" }.filter { path in
      do {
        guard let lock = try files.lock(lockFile(of: path)) else { return false }
        return !EvaluationFolder(path: path, lock: lock).remove()
      } catch {
        // Another evaluation can have removed it meanwhile.
        return FileManager.default.fileExists(atPath: path)
      }
    }
  }

  /// Whether nothing of it is left.
  func remove() -> Bool {
    defer { lock.release() }
    do {
      try SystemSetupFiles().remove(path)
      return true
    } catch {
      return false
    }
  }
}
