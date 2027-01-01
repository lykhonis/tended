import Foundation

enum ProfileLock {
  static let folderPrefix = "chrome-"

  static func profile(in place: String) -> String { "\(place)/profile" }

  static func processID(in profile: String) throws -> Int32? {
    let lock = "\(profile)/SingletonLock"
    var status = stat()
    guard lstat(lock, &status) == 0 else {
      if errno == ENOENT || errno == ENOTDIR { return nil }
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
    guard status.st_mode & S_IFMT == S_IFLNK else { return nil }
    let target = try FileManager.default.destinationOfSymbolicLink(atPath: lock)
    guard let dash = target.lastIndex(of: "-"), let processID = Int32(target[target.index(after: dash)...]),
      processID > 0
    else { return nil }
    return processID
  }

  static func isHeld(below folder: String, by isLiving: (Int32) -> Bool) throws -> Bool {
    guard FileManager.default.fileExists(atPath: folder) else { return false }
    for place in try FileManager.default.contentsOfDirectory(atPath: folder) where place.hasPrefix(folderPrefix) {
      if let processID = try processID(in: profile(in: "\(folder)/\(place)")), isLiving(processID) { return true }
    }
    return false
  }
}
