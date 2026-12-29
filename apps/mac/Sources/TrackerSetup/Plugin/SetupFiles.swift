import Foundation

public enum EntryKind: Sendable, Equatable {
  case file, folder
  /// A symbolic link, or anything else that is neither.
  case other
}

public struct FileLock: Sendable {
  public let release: @Sendable () -> Void

  public init(release: @escaping @Sendable () -> Void) {
    self.release = release
  }
}

/// The file system, as the installer uses it. What it creates is for the owner only.
public protocol SetupFiles: Sendable {
  /// What is at the path itself, without following a symbolic link there. `nil` when there is nothing.
  func kind(of path: String) throws -> EntryKind?

  /// The path without symbolic links, or `nil` when it leads to nothing.
  func resolve(_ path: String) -> String?

  /// The identifier of the volume that holds an existing path.
  func volume(of path: String) throws -> Int32

  /// Everything below the folder, as sorted paths relative to it, so each folder comes before what it holds.
  func contents(of folder: String) throws -> [String]

  func read(_ file: String) throws -> Data

  /// Fails when something is at the path already.
  func createFolder(_ path: String) throws

  /// Fails when something is at the path already.
  func createFile(_ path: String, _ content: Data) throws

  /// One step inside a volume. Fails when something is at the target already, or when that is on another volume.
  func move(_ path: String, to target: String) throws

  /// Removes a file, a symbolic link without what it leads to, or a folder with everything in it, also when its owner
  /// has no write access there.
  func remove(_ path: String) throws

  /// Gives the owner write access to the folder itself. Without it a folder can be neither moved nor emptied.
  func allowWriting(_ folder: String) throws

  /// Returns when the file, or the list of what the folder holds, would outlast a loss of power.
  func writeThrough(_ path: String) throws

  /// Locks a file against every other lock on it, also in another process, and creates it when it is missing. `nil`
  /// when it is locked already. The system releases the lock of a process that dies.
  func lock(_ file: String) throws -> FileLock?

  /// Leaves a folder that holds something.
  func removeFolderIfEmpty(_ path: String) throws
}
