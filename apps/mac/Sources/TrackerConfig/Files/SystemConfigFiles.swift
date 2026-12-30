import Foundation
import System
import TrackerCore
import TrackerFiles

/// The configuration folder on disk. Everything happens inside the opened folder, so a link that takes its place at any
/// moment leads nowhere. The way to the folder may have links.
public struct SystemConfigFiles: ConfigFiles {
  /// The most that is read. The largest configuration that can be accepted is far smaller.
  private static let mostBytes = 4 * 1_024 * 1_024
  private static let ownerOnly: mode_t = 0o700

  public let paths: ConfigPaths
  private let folder: String
  private let applicationSupport: String

  /// No link in the folder is followed into `applicationSupport`, the folder of the app's own data.
  public init(folder: String, applicationSupport: String) {
    self.folder = folder
    self.applicationSupport = applicationSupport
    func path(_ file: ConfigFile) -> String { "\(folder)/\(file.rawValue)" }
    paths = ConfigPaths(
      config: path(.config), schema: path(.schema), status: path(.status), guide: path(.guide))
  }

  public func prepareFolder() throws {
    try openOrCreateFolder().close()
  }

  public func read(_ file: ConfigFile) -> ConfigFileContent {
    do {
      let folder = try openFolder()
      return try folder.closeAfter { content(of: file, in: folder) }
    } catch Errno.noSuchFileOrDirectory {
      return .missing
    } catch is ConfigFolderError {
      return .unreadable(.folder)
    } catch {
      return .unreadable(.system(error as? Errno ?? .ioError))
    }
  }

  public func replace(_ file: ConfigFile, with content: Data, ifStill expected: ConfigFileContent?) throws -> Bool {
    let folder = try openOrCreateFolder()
    return try folder.closeAfter {
      let temporary = Self.temporaryName(of: file)
      // One that an app left which ended in the middle of a write.
      try removeIfThere(temporary, in: folder)
      defer { unlinkat(folder.rawValue, temporary, 0) }
      try create(temporary, content, in: folder)
      guard expected == nil || self.content(of: file, in: folder) == expected else { return false }
      try check(renameat(folder.rawValue, temporary, folder.rawValue, file.rawValue))
      // The store keeps the hash of this text next. If the old file came back after a loss of power, it would look like
      // an edit of the owner.
      try writeThrough(folder)
      return true
    }
  }

  public func changes() throws -> AsyncStream<Set<String>> {
    guard access(folder, F_OK) == 0 else { throw ConfigFolderError.notWatched(path: folder) }
    do {
      // Every change counts, because each has other names.
      return try FolderEvents(folder: folder).stream { change, names in
        if !change.names.isEmpty { names.yield(change.names) }
        if change.hasUnnamed { names.yield([]) }
      }
    } catch {
      throw ConfigFolderError.notWatched(path: folder)
    }
  }

  /// No editor and no tool uses such a name for a file of its own, so nothing of anybody else is ever removed.
  static func temporaryName(of file: ConfigFile) -> String { ".\(file.rawValue).written-by-app" }

  // MARK: The folder

  private func openOrCreateFolder() throws -> FileDescriptor {
    let folder = try openFolder(orCreate: true)
    do {
      var status = stat()
      try check(fstat(folder.rawValue, &status))
      if status.st_mode & ~S_IFMT & ~Self.ownerOnly != 0 { try check(fchmod(folder.rawValue, Self.ownerOnly)) }
      try clearAccessList(folder)
      return folder
    } catch {
      try? folder.close()
      throw error
    }
  }

  private func openFolder(orCreate: Bool) throws -> FileDescriptor {
    do {
      return try openFolder()
    } catch Errno.noSuchFileOrDirectory where orCreate {
      try FileManager.default.createDirectory(
        atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: Self.ownerOnly])
      return try openFolder()
    }
  }

  private func openFolder() throws -> FileDescriptor {
    let opened: FileDescriptor
    do {
      opened = try FileDescriptor.open(
        FilePath(folder), .readOnly, options: [.directory, .noFollow, .closeOnExec])
    } catch let error as Errno where error == .notDirectory || error == .tooManySymbolicLinkLevels {
      throw ConfigFolderError.notAFolder(path: folder)
    }
    var status = stat()
    guard fstat(opened.rawValue, &status) == 0, status.st_uid == geteuid() else {
      try opened.close()
      throw ConfigFolderError.otherOwner(path: folder)
    }
    return opened
  }

  // MARK: A file in it

  private func content(of file: ConfigFile, in folder: FileDescriptor) -> ConfigFileContent {
    var entry = stat()
    guard fstatat(folder.rawValue, file.rawValue, &entry, AT_SYMLINK_NOFOLLOW) == 0 else { return notOpened(nil) }
    let isLinked = entry.st_mode & S_IFMT == S_IFLNK
    var path = file.rawValue
    if isLinked {
      switch linkTarget(of: file, in: folder) {
      case .success(let target): path = target
      case .failure(.noSuchFileOrDirectory): return .unreadable(.brokenLink, FileIdentity(entry))
      case .failure(let error): return .unreadable(.system(error), FileIdentity(entry))
      }
      // Not the identity of the target: the data of the app changes all the time.
      guard !isRefused(path) else { return .unreadable(.refusedLink, FileIdentity(entry)) }
    }
    // The path of a target has no link left, and one that takes its place is not followed. Without O_NONBLOCK, opening
    // a pipe would wait for a writer.
    let descriptor = openat(folder.rawValue, path, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW_ANY)
    guard descriptor >= 0 else {
      let error = errno
      var target = stat()
      let isFound = fstatat(folder.rawValue, path, &target, AT_SYMLINK_NOFOLLOW) == 0
      // The target of a link can go away at any moment. The link itself is still there, so the file is not missing.
      if isLinked, error == ENOENT { return .unreadable(.brokenLink, FileIdentity(entry)) }
      errno = error
      return notOpened(FileIdentity(isFound ? target : entry))
    }
    let opened = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    var status = stat()
    guard fstat(descriptor, &status) == 0 else { return notOpened(FileIdentity(entry)) }
    let identity = FileIdentity(status)
    guard status.st_mode & S_IFMT == S_IFREG else { return .unreadable(.notAFile, identity) }
    do {
      let data = try opened.read(upToCount: Self.mostBytes + 1) ?? Data()
      return data.count > Self.mostBytes ? .unreadable(.tooLarge, identity) : .text(data, isLinked: isLinked)
    } catch {
      return .unreadable(.system(.ioError), identity)
    }
  }

  /// By `errno`.
  private func notOpened(_ identity: FileIdentity?) -> ConfigFileContent {
    let error = Errno(rawValue: errno)
    return error == .noSuchFileOrDirectory ? .missing : .unreadable(.system(error), identity)
  }

  /// The path at the end of all links.
  private func linkTarget(of file: ConfigFile, in folder: FileDescriptor) -> Result<String, Errno> {
    var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
    guard fcntl(folder.rawValue, F_GETPATH, &buffer) == 0,
      let target = realpath(FilePath(platformString: buffer).appending(file.rawValue).string, nil)
    else { return .failure(Errno(rawValue: errno)) }
    defer { free(target) }
    return .success(String(cString: target))
  }

  /// Whether the path leads into the data of the app or to a device. A folder counts by its identity, because it can
  /// have several paths. Closing a file of the database would take away the locks that the app holds on it, so this is
  /// decided before anything is opened.
  private func isRefused(_ target: String) -> Bool {
    var refused: [stat] = []
    for folder in [applicationSupport, "/dev"] {
      var status = stat()
      if stat(folder, &status) == 0 { refused.append(status) } else if errno != ENOENT { return true }
    }
    var path = FilePath(target)
    repeat {
      var status = stat()
      guard lstat(path.string, &status) == 0 else { return true }
      if refused.contains(where: { $0.st_dev == status.st_dev && $0.st_ino == status.st_ino }) { return true }
    } while path.removeLastComponent()
    return false
  }

  private func create(_ name: String, _ content: Data, in folder: FileDescriptor) throws {
    let descriptor = openat(
      folder.rawValue, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, S_IRUSR | S_IWUSR)
    try check(descriptor)
    let file = FileDescriptor(rawValue: descriptor)
    try file.closeAfter {
      try clearAccessList(file)
      _ = try file.writeAll(content)
      try writeThrough(file)
    }
  }

  /// Permissions do not end what a list allows, and a new file inherits the list of its folder.
  private func clearAccessList(_ file: FileDescriptor) throws {
    guard let list = acl_get_fd_np(file.rawValue, ACL_TYPE_EXTENDED) else {
      // There is none, or the volume knows none.
      guard [ENOENT, ENOTSUP, EOPNOTSUPP].contains(errno) else { throw Errno(rawValue: errno) }
      return
    }
    acl_free(UnsafeMutableRawPointer(list))
    guard let none = acl_init(0) else { throw Errno(rawValue: errno) }
    defer { acl_free(UnsafeMutableRawPointer(none)) }
    try check(acl_set_fd_np(file.rawValue, none, ACL_TYPE_EXTENDED))
  }

  private func removeIfThere(_ name: String, in folder: FileDescriptor) throws {
    guard unlinkat(folder.rawValue, name, 0) != 0 else { return }
    let error = Errno(rawValue: errno)
    guard error == .noSuchFileOrDirectory else { throw error }
  }

  /// Returns when the content would outlast a loss of power. `fsync` alone leaves it in the cache of the disk, and not
  /// every volume knows the other call.
  private func writeThrough(_ file: FileDescriptor) throws {
    if fcntl(file.rawValue, F_FULLFSYNC) != 0 { try check(fsync(file.rawValue)) }
  }

  /// For calls that give a negative number after an error.
  private func check(_ result: Int32) throws {
    guard result >= 0 else { throw Errno(rawValue: errno) }
  }
}

extension FileIdentity {
  fileprivate init(_ status: stat) {
    self.init(
      device: status.st_dev, number: status.st_ino, size: status.st_size,
      modifiedSeconds: status.st_mtimespec.tv_sec, modifiedNanoseconds: status.st_mtimespec.tv_nsec)
  }
}
