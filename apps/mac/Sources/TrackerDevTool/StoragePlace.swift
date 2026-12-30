import Foundation
import TrackerSetup

/// Where a file ends up when it is written, with every symbolic link followed.
enum StoragePlace {
  /// The folder that macOS gives the current user for temporary files, whatever the environment says.
  static func temporaryFolder() -> String? {
    var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
    guard confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count) > 0 else { return nil }
    return buffer.withUnsafeBufferPointer { $0.baseAddress.map { String(cString: $0) } }
  }

  /// False when it cannot be told, as for a link that leads to nothing.
  static func isInside(_ folder: String, path: String) -> Bool {
    guard path.hasPrefix("/"), let folder = SystemSetupFiles().resolve(folder), let place = resolve(path) else {
      return false
    }
    return place.hasPrefix("\(folder)/")
  }

  /// The end of the path does not have to exist yet.
  private static func resolve(_ path: String) -> String? {
    let files = SystemSetupFiles()
    if let resolved = files.resolve(path) { return resolved }
    let url = URL(filePath: path)
    guard case .some(.none) = try? files.kind(of: path), ![".", "..", "/"].contains(url.lastPathComponent) else {
      return nil
    }
    return resolve(url.deletingLastPathComponent().path(percentEncoded: false)).map { "\($0)/\(url.lastPathComponent)" }
  }
}
