import Foundation
import GRDB
import System

/// The database could not be copied before a migration, so nothing was migrated and the file is as it was.
public struct MigrationCopyError: Error {
  /// Where the copy should be.
  public let path: String
  public let cause: any Error
}

/// The copy of the database file that is made next to it before a migration changes it. The app never deletes it.
struct MigrationCopy {
  let databasePath: String

  /// Replaces an older copy of the same name, and only by a whole one. The caller holds the write lock of the
  /// database, so the copy is exactly what the migration starts from, with the rows that are still in a write-ahead
  /// log. It is on the disk before this returns, and only the owner can read it.
  func make(before migration: String) throws(MigrationCopyError) {
    let path = "\(databasePath).before-\(migration)"
    let partial = "\(path).partial"
    do {
      try remove(partial)
      do {
        try writeDatabase(to: partial)
        // SQLite makes the file itself, with the permissions it gives every database.
        try check(chmod(partial, S_IRUSR | S_IWUSR))
        try writeThrough(partial)
        try check(rename(partial, path))
      } catch {
        // It would keep taking the space whose lack can be the cause. The next copy tries again to remove it.
        try? remove(partial)
        throw error
      }
      try writeThrough(URL(filePath: path).deletingLastPathComponent().path(percentEncoded: false))
    } catch {
      throw MigrationCopyError(path: path, cause: error)
    }
  }

  private func writeDatabase(to file: String) throws {
    var configuration = Configuration()
    configuration.readonly = true
    let source = try DatabaseQueue(path: databasePath, configuration: configuration)
    try source.vacuum(into: file)
    try source.close()
  }

  private func writeThrough(_ path: String) throws {
    let file = try FileDescriptor.open(FilePath(path), .readOnly, options: [.noFollow, .closeOnExec])
    try file.closeAfter {
      // `fsync` alone leaves the content in the cache of the disk. Not every volume knows the other call.
      if fcntl(file.rawValue, F_FULLFSYNC) != 0 { try check(fsync(file.rawValue)) }
    }
  }

  /// Only a file, never a folder.
  private func remove(_ file: String) throws {
    guard unlink(file) != 0 else { return }
    let error = Errno(rawValue: errno)
    guard error == .noSuchFileOrDirectory else { throw error }
  }

  private func check(_ result: Int32) throws {
    guard result == 0 else { throw Errno(rawValue: errno) }
  }
}
