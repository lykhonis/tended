/// One start of the app, in milliseconds since 1970 in UTC.
public struct AppRun: Sendable, Equatable, Codable {
  public let startedAt: Int64
  public let lastAliveAt: Int64
  /// nil: still running, or it did not stop cleanly.
  public let stoppedAt: Int64?

  public init(startedAt: Int64, lastAliveAt: Int64, stoppedAt: Int64?) {
    self.startedAt = startedAt
    self.lastAliveAt = lastAliveAt
    self.stoppedAt = stoppedAt
  }
}
