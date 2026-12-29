/// How long a run counts as running, and a view as focused, after its last sign of life.
public enum SignOfLife {
  public static let timeoutSeconds = 150

  /// Whether the last sign of life is at most the timeout before `now`.
  static func isFresh(_ lastSign: Int64, now: Int64) -> Bool {
    now - lastSign <= Int64(timeoutSeconds) * 1000
  }
}
