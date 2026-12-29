import Foundation
import TrackerCore

/// The spool folder on disk. It follows no symbolic link inside the folder.
public struct SystemSpoolFiles: SpoolFiles {
  public let folder: String
  private let userID: uid_t

  public init(folder: String, userID: uid_t = geteuid()) {
    self.folder = folder
    self.userID = userID
  }

  public func folderState() -> SpoolFolderState {
    var isFolder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue else {
      return .missing
    }
    return access(folder, R_OK | W_OK | X_OK) == 0 ? .ok : .notWritable
  }

  public func list() throws -> [SpoolFile] {
    try FileManager.default.contentsOfDirectory(atPath: folder)
      .compactMap(SpoolFileName.init)
      .compactMap(find)
  }

  public func read(_ file: SpoolFile, from offset: Int64, count: Int) throws -> Data? {
    // Without O_NONBLOCK, opening a pipe that took the file's place would wait for a writer.
    let descriptor = open(path(file.name), O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
    guard descriptor >= 0 else {
      let code = errno
      guard code == ENOENT || code == ELOOP else { throw systemError(code) }
      return nil
    }
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    var status = stat()
    guard fstat(descriptor, &status) == 0 else { throw systemError(errno) }
    guard let opened = spoolFile(file.name, status), opened.isSameFile(as: file) else { return nil }
    try handle.seek(toOffset: UInt64(offset))
    return try handle.read(upToCount: count) ?? Data()
  }

  public func delete(_ file: SpoolFile, ifSizeIs size: Int64) throws -> Bool {
    guard let current = try find(file.name), current.isSameFile(as: file), current.size == size else { return false }
    guard unlink(path(file.name)) == 0 else { throw systemError(errno) }
    return true
  }

  private func path(_ name: SpoolFileName) -> String { "\(folder)/\(name.text)" }

  private func find(_ name: SpoolFileName) throws -> SpoolFile? {
    var status = stat()
    guard lstat(path(name), &status) == 0 else {
      let code = errno
      guard code == ENOENT else { throw systemError(code) }
      return nil
    }
    return spoolFile(name, status)
  }

  private func spoolFile(_ name: SpoolFileName, _ status: stat) -> SpoolFile? {
    guard status.st_mode & S_IFMT == S_IFREG, status.st_uid == userID else { return nil }
    return SpoolFile(name: name, device: status.st_dev, inode: status.st_ino, size: status.st_size)
  }

  private func systemError(_ code: Int32) -> POSIXError {
    POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
  }
}
