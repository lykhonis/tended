/// What this build may do on the Mac of the owner.
public struct BuildMode: Sendable, Equatable {
  /// A debug build changes only the plugin of the separate opencode.
  let canChangePlugin: Bool
  public let canStartAtLogin: Bool
  /// The separate opencode leaves nothing behind, and preferences are always those of the user.
  let mayWritePreferences: Bool

  /// `isInSandbox` tells whether the app runs in the separate opencode.
  init(isDebug: Bool, isInSandbox: Bool) {
    canChangePlugin = !isDebug || isInSandbox
    mayWritePreferences = !isInSandbox
    canStartAtLogin = !isDebug
  }

  public init(isInSandbox: Bool) {
    #if DEBUG
      self.init(isDebug: true, isInSandbox: isInSandbox)
    #else
      self.init(isDebug: false, isInSandbox: isInSandbox)
    #endif
  }
}
