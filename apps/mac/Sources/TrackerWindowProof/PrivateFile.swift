import Foundation

enum PrivateFile {
  static func makeFolder(_ path: String) throws {
    if mkdir(path, 0o700) == 0 { return }
    switch errno {
    case ENOENT:
      try makeFolder(URL(filePath: path).deletingLastPathComponent().path)
      guard mkdir(path, 0o700) == 0 else { throw lastError() }
    case EEXIST:
      var status = stat()
      guard lstat(path, &status) == 0 else { throw lastError() }
      guard status.st_mode & S_IFMT == S_IFDIR, status.st_uid == getuid() else { throw POSIXError(.EPERM) }
      guard chmod(path, 0o700) == 0 else { throw lastError() }
    default: throw lastError()
    }
  }

  static func write(_ data: Data, to path: String) throws {
    try makeFolder(URL(filePath: path).deletingLastPathComponent().path)
    let unfinished = "\(path).new"
    unlink(unfinished)
    let descriptor = open(unfinished, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
    guard descriptor >= 0 else { throw lastError() }
    let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    try file.write(contentsOf: data)
    try file.close()
    guard Darwin.rename(unfinished, path) == 0 else { throw lastError() }
  }

  private static func lastError() -> POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
}
