import Foundation
import System

public struct SystemSetupFiles: SetupFiles {
  public init() {}

  public func kind(of path: String) throws -> EntryKind? {
    var status = stat()
    guard lstat(path, &status) == 0 else {
      let error = Errno(rawValue: errno)
      guard error == .noSuchFileOrDirectory else { throw error }
      return nil
    }
    return switch status.st_mode & S_IFMT {
    case S_IFREG: .file
    case S_IFDIR: .folder
    default: .other
    }
  }

  public func resolve(_ path: String) -> String? {
    guard let resolved = realpath(path, nil) else { return nil }
    defer { free(resolved) }
    return String(cString: resolved)
  }

  public func volume(of path: String) throws -> Int32 {
    var status = stat()
    try check(stat(path, &status))
    return status.st_dev
  }

  public func contents(of folder: String) throws -> [String] {
    try FileManager.default.subpathsOfDirectory(atPath: folder).sorted()
  }

  public func read(_ file: String) throws -> Data {
    try Data(contentsOf: URL(filePath: file))
  }

  public func createFolder(_ path: String) throws {
    try check(mkdir(path, S_IRWXU))
  }

  public func createFile(_ path: String, _ content: Data) throws {
    let file = try FileDescriptor.open(
      FilePath(path), .writeOnly, options: [.create, .exclusiveCreate, .closeOnExec], permissions: .ownerReadWrite)
    _ = try file.closeAfter { try file.writeAll(content) }
  }

  public func move(_ path: String, to target: String) throws {
    try check(renamex_np(path, target, UInt32(RENAME_EXCL)))
  }

  public func remove(_ path: String) throws {
    try allowEmptying(path)
    try FileManager.default.removeItem(atPath: path)
  }

  public func allowWriting(_ folder: String) throws {
    var status = stat()
    try check(lstat(folder, &status))
    try check(fchmodat(AT_FDCWD, folder, status.st_mode & ~S_IFMT | S_IRWXU, AT_SYMLINK_NOFOLLOW))
  }

  public func writeThrough(_ path: String) throws {
    let file = try FileDescriptor.open(FilePath(path), .readOnly, options: [.noFollow, .closeOnExec])
    try file.closeAfter {
      // `fsync` alone leaves the content in the cache of the disk. Not every volume knows the other call.
      if fcntl(file.rawValue, F_FULLFSYNC) != 0 { try check(fsync(file.rawValue)) }
    }
  }

  public func lock(_ file: String) throws -> FileLock? {
    // Closed in a child process, which would otherwise hold the lock on after this one has ended.
    let descriptor = try FileDescriptor.open(
      FilePath(file), .readWrite, options: [.create, .noFollow, .closeOnExec], permissions: .ownerReadWrite)
    guard flock(descriptor.rawValue, LOCK_EX | LOCK_NB) == 0 else {
      let error = Errno(rawValue: errno)
      try descriptor.close()
      guard error == .wouldBlock else { throw error }
      return nil
    }
    return FileLock {
      // A child process that is just being started can still share the file, and closing it here would not end the lock.
      flock(descriptor.rawValue, LOCK_UN)
      try? descriptor.close()
    }
  }

  public func removeFolderIfEmpty(_ path: String) throws {
    guard rmdir(path) != 0 else { return }
    let error = Errno(rawValue: errno)
    guard error == .directoryNotEmpty else { throw error }
  }

  private func allowEmptying(_ path: String) throws {
    guard try kind(of: path) == .folder else { return }
    try allowWriting(path)
    for name in try FileManager.default.contentsOfDirectory(atPath: path) { try allowEmptying("\(path)/\(name)") }
  }

  private func check(_ result: Int32) throws {
    guard result == 0 else { throw Errno(rawValue: errno) }
  }
}
