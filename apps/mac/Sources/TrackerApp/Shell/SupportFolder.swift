import Foundation
import TrackerCore
import TrackerSetup

/// The folder that holds everything the app stores.
public enum SupportFolder {
  /// Creates the folder and the spool for the owner only, and takes the folder for this copy of the app. `nil` when
  /// another copy has it. The system gives it back when the app ends.
  public static func claim(_ paths: AppPaths, files: any SetupFiles) throws -> FileLock? {
    for folder in [paths.applicationSupport, paths.spool] {
      try FileManager.default.createDirectory(
        atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    return try files.lock("\(paths.applicationSupport)/app.lock")
  }
}
