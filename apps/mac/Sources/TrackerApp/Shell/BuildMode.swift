import TrackerSetup

/// What this build may do on the Mac of the owner.
public struct BuildMode: Sendable, Equatable {
  let canChangePlugin: Bool
  public let canStartAtLogin: Bool
  /// The separate opencode leaves nothing behind, and preferences are always those of the user.
  let mayWritePreferences: Bool

  /// `isInSandbox` tells whether the app runs in the separate opencode.
  init(isDebug: Bool, isInSandbox: Bool) {
    canChangePlugin = SandboxRule.allowsChanging(isDebug: isDebug, isInSandbox: isInSandbox)
    mayWritePreferences = !isInSandbox
    canStartAtLogin = !isDebug
  }

  public init(isInSandbox: Bool) {
    self.init(isDebug: SandboxRule.isDebugBuild, isInSandbox: isInSandbox)
  }
}
