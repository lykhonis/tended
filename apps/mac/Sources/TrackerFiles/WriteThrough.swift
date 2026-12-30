import Darwin
import System

extension FileDescriptor {
  /// Returns when what was written to the file or changed in the folder would outlast a loss of power. `fsync` alone
  /// leaves it in the cache of the disk, and not every volume knows the other call.
  public func writeThrough() throws {
    if fcntl(rawValue, F_FULLFSYNC) != 0, fsync(rawValue) != 0 { throw Errno(rawValue: errno) }
  }
}

extension FilePath {
  /// For a file or a folder that is closed. A symbolic link in its place is an error.
  public func writeThrough() throws {
    let file = try FileDescriptor.open(self, .readOnly, options: [.noFollow, .closeOnExec])
    try file.closeAfter { try file.writeThrough() }
  }
}
