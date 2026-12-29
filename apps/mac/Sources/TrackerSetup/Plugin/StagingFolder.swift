import Foundation
import System
import TrackerCore

/// Where a folder of ours is built, and where a folder that is taken away goes before it is deleted.
struct StagingFolder {
  let files: any SetupFiles
  let paths: AppPaths
  let owned: OwnedFolder

  /// A folder that was taken away and is not known to be ours. Only what has another name here is ever deleted.
  private var unjudged: String { "\(paths.staging)/unjudged" }

  /// Something that an earlier operation left and that cannot be deleted may stay, so a new entry needs a new name.
  func newPath() -> String { "\(paths.staging)/new-\(UUID().uuidString)" }

  /// `folder` is where our folder goes. A folder that an earlier operation took from there and that is not ours goes
  /// back.
  func empty(folder: String) throws {
    if try files.kind(of: paths.staging) == .folder { _ = try judge(takenFrom: folder) }
    if try files.kind(of: paths.staging) != nil {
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
  func takeAway(_ folder: String) throws {
    do {
      try move(folder, to: unjudged)
    } catch Errno.permissionDenied {
      guard try whose(folder) != .foreign else { throw InstallError.foreignFolder }
      // A folder that its owner cannot write to cannot be moved to another one.
      try files.allowWriting(folder)
      try move(folder, to: unjudged)
    }
    if let removed = try judge(takenFrom: folder) { try files.remove(removed) }
  }

  func move(_ path: String, to target: String) throws {
    do {
      try files.move(path, to: target)
    } catch Errno.improperLink {
      throw InstallError.otherVolume
    }
  }

  /// Gives a folder of ours a name under which it may be deleted, and gives that name. Anything else goes back.
  private func judge(takenFrom folder: String) throws -> String? {
    switch try whose(unjudged) {
    case .absent: return nil
    case .foreign: throw giveBack(to: folder)
    case .damaged, .whole:
      let removed = "\(paths.staging)/removed-\(UUID().uuidString)"
      try move(unjudged, to: removed)
      return removed
    }
  }

  private func giveBack(to folder: String) -> InstallError {
    if moves(unjudged, to: folder) { return .foreignFolder }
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

  private func whose(_ folder: String) throws -> InstalledFolder {
    try InstalledFolder(at: folder, as: owned, files: files)
  }
}
