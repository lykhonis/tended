import TrackerCore

/// Keeps a debug build away from the owner's configuration of opencode.
public enum SandboxRule {
  public static var isDebugBuild: Bool {
    #if DEBUG
      true
    #else
      false
    #endif
  }

  /// A debug build may change only the plugin of the separate opencode, and only when it runs there.
  public static func allowsChanging(isDebug: Bool, isInSandbox: Bool) -> Bool { !isDebug || isInSandbox }

  /// A release build may change any folder, a debug build only one inside the separate opencode. No argument lifts this.
  static func allowsChanging(_ folder: String, environment: [String: String], files: any SetupFiles) -> Bool {
    let sandbox = try? AppPaths.sandbox(in: environment)
    guard allowsChanging(isDebug: isDebugBuild, isInSandbox: sandbox != nil) else { return false }
    guard isDebugBuild else { return true }
    guard let allowed = sandbox.flatMap(files.resolve), let changed = files.resolve(folder) else { return false }
    return changed.hasPrefix("\(allowed)/")
  }
}
