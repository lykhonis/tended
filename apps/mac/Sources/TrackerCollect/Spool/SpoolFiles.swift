import Foundation
import TrackerCore

/// A file as it was when the folder was listed.
public struct SpoolFile: Sendable, Equatable {
  public let name: SpoolFileName
  public let device: Int32
  public let inode: UInt64
  public let size: Int64

  public init(name: SpoolFileName, device: Int32, inode: UInt64, size: Int64) {
    self.name = name
    self.device = device
    self.inode = inode
    self.size = size
  }

  func isSameFile(as other: SpoolFile) -> Bool {
    (name, device, inode) == (other.name, other.device, other.inode)
  }
}

/// The spool folder, as the reader uses it.
public protocol SpoolFiles: Sendable {
  var folder: String { get }

  func folderState() -> SpoolFolderState

  /// The regular files of the current user with a spool file name, in no order.
  func list() throws -> [SpoolFile]

  /// At most `count` bytes, and fewer only at the end of the file. `nil` when the listed file is no longer there.
  func read(_ file: SpoolFile, from offset: Int64, count: Int) throws -> Data?

  /// Deletes the listed file if it is still there with this size. Returns whether it did.
  func delete(_ file: SpoolFile, ifSizeIs size: Int64) throws -> Bool
}
