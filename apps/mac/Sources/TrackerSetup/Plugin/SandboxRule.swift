import TrackerCore

/// Keeps a debug build away from the owner's configuration of opencode.
enum SandboxRule {
  /// A release build may change any folder. A debug build may change only one inside the separate opencode, and only
  /// when it runs there. No argument lifts this.
  static func allowsChanging(_ folder: String, environment: [String: String], files: any SetupFiles) -> Bool {
    #if DEBUG
      guard let sandbox = try? AppPaths.sandbox(in: environment),
        let allowed = files.resolve(sandbox), let changed = files.resolve(folder)
      else { return false }
      return changed.hasPrefix("\(allowed)/")
    #else
      return true
    #endif
  }
}
