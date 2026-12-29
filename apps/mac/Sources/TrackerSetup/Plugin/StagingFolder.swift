import Foundation
import System
import TrackerCore

/// Where a folder of ours is built, and where a folder that is taken away goes before it is deleted.
struct StagingFolder {
  let files: any SetupFiles
  let paths: AppPaths
  /// Every folder of ours that an operation takes away. Its unjudged name here is the only one that is not deleted.
  let owned: [OwnedFolder]
  /// Whether the app may put something into this folder, which can be missing.
  let allowsChanging: (_ parent: String) throws -> Bool

  /// Something that an earlier operation left and that cannot be deleted may stay, so a new entry needs a new name.
  func newPath() -> String { "\(paths.staging)/new-\(UUID().uuidString)" }

  /// A folder that an earlier operation took from the place of ours, and that is not ours, goes back.
  func giveBackLeftover(of folder: OwnedFolder) throws {
    if try files.kind(of: paths.staging) == .folder { _ = try judge(folder) }
  }

  /// Deletes nothing while it holds a folder that is not known to be ours.
  func empty() throws {
    if try files.kind(of: paths.staging) != nil, try !holdsUnjudged() {
      // What cannot be deleted was reported by the operation that left it, and must not block every later one.
      try? files.remove(paths.staging)
    }
    switch try files.kind(of: paths.staging) {
    case nil: try files.createFolder(paths.staging)
    case .folder: break
    case .file, .other: throw Errno.notDirectory
    }
  }

  /// Takes a folder of ours away in one step, then deletes it. Another program can put its own folder there at any
  /// moment, so whose it is counts only once nobody else can change it any more.
  func takeAway(_ folder: OwnedFolder) throws {
    do {
      try move(folder.path, to: unjudged(folder))
    } catch Errno.permissionDenied {
      guard try InstalledFolder(at: folder.path, as: folder, files: files) != .foreign else {
        throw InstallError.foreignFolder
      }
      // A folder that its owner cannot write to cannot be moved to another one.
      try files.allowWriting(folder.path)
      try move(folder.path, to: unjudged(folder))
    }
    if let removed = try judge(folder) { try files.remove(removed) }
  }

  func move(_ path: String, to target: String) throws {
    do {
      try files.move(path, to: target)
    } catch Errno.improperLink {
      throw InstallError.otherVolume
    }
  }

  private func holdsUnjudged() throws -> Bool {
    guard try files.kind(of: paths.staging) == .folder else { return false }
    return try owned.contains { try files.kind(of: unjudged($0)) != nil }
  }

  private func unjudged(_ folder: OwnedFolder) -> String { "\(paths.staging)/\(folder.unjudgedName)" }

  /// Gives a folder of ours a name under which it may be deleted, and gives that name. Anything else goes back.
  private func judge(_ folder: OwnedFolder) throws -> String? {
    let unjudged = unjudged(folder)
    switch try InstalledFolder(at: unjudged, as: folder, files: files) {
    case .absent: return nil
    case .foreign: throw giveBack(folder)
    case .damaged, .whole:
      let removed = "\(paths.staging)/removed-\(UUID().uuidString)"
      try move(unjudged, to: removed)
      return removed
    }
  }

  private func giveBack(_ folder: OwnedFolder) -> InstallError {
    let unjudged = unjudged(folder)
    // Its place can lead elsewhere than when it was taken from there.
    let isAllowed = (try? allowsChanging(folder.parent)) ?? false
    if isAllowed, moves(unjudged, to: folder.path) { return .foreignFolder }
    let kept = "\(paths.applicationSupport)/kept-\(UUID().uuidString)"
    return .foreignFolderKept(path: moves(unjudged, to: kept) ? kept : unjudged)
  }

  private func moves(_ path: String, to target: String) -> Bool {
    do {
      try files.move(path, to: target)
      return true
    } catch {
      return false
    }
  }
}
