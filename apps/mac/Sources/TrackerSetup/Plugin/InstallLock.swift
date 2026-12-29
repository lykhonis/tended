import TrackerCore

/// Keeps two copies of the app from changing the plugin at the same time.
struct InstallLock {
  private static let maximumWaits = 50
  private static let timeBetweenTries = Duration.milliseconds(100)

  let files: any SetupFiles
  /// The file is never deleted: a copy that waits for a deleted file would not see the lock on the next one.
  let path: String
  let wait: @Sendable (Duration) async throws -> Void

  init(files: any SetupFiles, paths: AppPaths, wait: @escaping @Sendable (Duration) async throws -> Void) {
    self.files = files
    self.path = "\(paths.applicationSupport)/installer.lock"
    self.wait = wait
  }

  /// Throws `busy` when another copy holds the lock for too long.
  func acquire() async throws -> FileLock {
    try files.createMissingFolders(to: files.parent(of: path))
    for _ in 1...Self.maximumWaits {
      if let lock = try files.lock(path) { return lock }
      try await wait(Self.timeBetweenTries)
    }
    guard let lock = try files.lock(path) else { throw InstallError.busy }
    return lock
  }
}
