import Foundation
import TrackerCore

/// A file as it was when the folder was listed.
public struct SpoolFile: Sendable, Equatable {
  public let name: SpoolFileName
  public let device: Int32
  public let inode: UInt64
  public let size: Int64
  /// Whether it was put aside, which happens only after its writer has ended.
  public let isAside: Bool

  public init(name: SpoolFileName, device: Int32, inode: UInt64, size: Int64, isAside: Bool) {
    self.name = name
    self.device = device
    self.inode = inode
    self.size = size
    self.isAside = isAside
  }

  func isSameFile(as other: SpoolFile) -> Bool {
    (name, device, inode) == (other.name, other.device, other.inode)
  }
}

/// The spool folder, and the one beside it for the files that are put aside, as the reader uses them.
public protocol SpoolFiles: Sendable {
  var folder: String { get }

  func folderState() -> SpoolFolderState

  /// The regular files of the current user with a spool file name in the spool folder, in no order.
  func list() throws -> [SpoolFile]

  /// Those that were put aside. None while the folder for them is not there.
  func listAside() throws -> [SpoolFile]

  /// At most `count` bytes, and fewer only at the end of the file. `nil` when the listed file is no longer there.
  func read(_ file: SpoolFile, from offset: Int64, count: Int) throws -> Data?

  /// Deletes the listed file if it is still there with this size. Returns whether it did.
  func delete(_ file: SpoolFile, ifSizeIs size: Int64) throws -> Bool

  /// Moves the listed file out of the spool folder in one step, if it is still there with this size. Returns whether it
  /// did.
  func putAside(_ file: SpoolFile, ifSizeIs size: Int64) throws -> Bool
}
