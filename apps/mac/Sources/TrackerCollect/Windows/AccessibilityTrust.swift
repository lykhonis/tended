import ApplicationServices

public enum AccessibilityTrust {
  public static func isTrusted(prompt: Bool) -> Bool {
    // Swift 6 refuses `kAXTrustedCheckOptionPrompt`, a global variable, so its value stands here.
    AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": prompt] as CFDictionary)
  }
}
