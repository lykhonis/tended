import Foundation

public enum Fixtures {
  public static func url(_ relativePath: String) -> URL {
    Repository.root.appending(path: "packages/fixtures").appending(path: relativePath)
  }

  public struct NoRecording: Error {}

  /// The folders with spool files that the plugin wrote: every one beside `v1`, which is made by hand.
  public static func recordedSpools() throws -> [URL] {
    let folders = try FileManager.default.contentsOfDirectory(
      at: url("spool"), includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles
    ).filter { try $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true && $0.lastPathComponent != "v1" }
    guard !folders.isEmpty else { throw NoRecording() }
    return folders
  }
}
