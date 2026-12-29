import Foundation

public enum LoginShell {
  /// The shell of the current user's account.
  public static func ofCurrentUser() -> String {
    guard let account = getpwuid(getuid()), let shell = account.pointee.pw_shell, shell.pointee != 0 else {
      return "/bin/zsh"
    }
    return String(cString: shell)
  }
}
