import Foundation

public enum ProcessCheck {
  /// Whether a process with this identifier exists, of any user.
  public static func exists(_ processID: Int32) -> Bool {
    kill(processID, 0) == 0 || errno != ESRCH
  }
}
