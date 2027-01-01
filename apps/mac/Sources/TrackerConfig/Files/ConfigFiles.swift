import Foundation
import System
import TrackerCore

/// The four files of the configuration folder.
public enum ConfigFile: String, Sendable, CaseIterable {
  case config = "config.yaml"
  case schema = "config.schema.json"
  case status = "status.yaml"
  case guide = "README.md"
}

/// What is in the place of a file.
public enum ConfigFileContent: Sendable, Equatable {
  case missing
  /// `isLinked` when it was read through a symbolic link.
  case text(Data, isLinked: Bool = false)
  /// The identity tells two files apart of which nobody knows the text. nil when there is no file to tell apart.
  case unreadable(UnreadableFile, FileIdentity? = nil)
}

/// Tells the file that the owner was shown from any other, so that a press for one never counts for another.
public enum ConfigFileID: Sendable, Hashable {
  case text(sha256: String)
  /// Nobody knows its text.
  case unreadable(UnreadableFile, FileIdentity?)
}

public struct FileIdentity: Sendable, Hashable {
  public let device: Int32
  public let number: UInt64
  public let size: Int64
  public let modifiedSeconds: Int
  public let modifiedNanoseconds: Int

  public init(device: Int32, number: UInt64, size: Int64, modifiedSeconds: Int, modifiedNanoseconds: Int) {
    self.device = device
    self.number = number
    self.size = size
    self.modifiedSeconds = modifiedSeconds
    self.modifiedNanoseconds = modifiedNanoseconds
  }
}

public enum UnreadableFile: Sendable, Hashable {
  /// A symbolic link that leads to nothing, such as to a volume that is not there.
  case brokenLink
  /// A symbolic link to the data of the app or to a device. It is not opened.
  case refusedLink
  /// A folder, a pipe or anything else that is no regular file.
  case notAFile
  /// Far more than any configuration has.
  case tooLarge
  /// The configuration folder itself is a link, no folder, or of another user.
  case folder
  case system(Errno)
}

public enum ConfigFolderError: Error, Equatable {
  /// Something else is in its place, or a symbolic link, which the app does not follow.
  case notAFolder(path: String)
  case otherOwner(path: String)
  case notWatched(path: String)
}

/// The configuration folder, as the service uses it. What it creates is for the owner only.
public protocol ConfigFiles: Sendable {
  var paths: ConfigPaths { get }

  /// Creates the folder when it is missing, and closes it to everybody but the owner.
  func prepareFolder() throws

  /// The whole file. A symbolic link in its place is followed, unless it leads to the data of the app or to a device.
  func read(_ file: ConfigFile) -> ConfigFileContent

  /// Puts a new file in the place of the old one in one step, so there is always a whole one. With `expected`, the
  /// file is read once more just before that step, and when it holds something else it is left alone and the result is
  /// false. A symbolic link in its place is replaced, and what it leads to stays as it is.
  func replace(_ file: ConfigFile, with content: Data, ifStill expected: ConfigFileContent?) throws -> Bool

  /// Gives the names of the entries that each change of the folder touched, from the moment of the call until the
  /// stream is cancelled. No name means that any entry may have changed.
  func changes() throws -> AsyncStream<Set<String>>
}
