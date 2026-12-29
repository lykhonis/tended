/// A finished history import: the time it covered and the sessions it stored completely.
public struct ImportRecord: Sendable, Equatable, Codable {
  public let range: TimeRange
  public let sessionIDs: Set<String>

  public init(range: TimeRange, sessionIDs: Set<String>) {
    self.range = range
    self.sessionIDs = sessionIDs
  }
}
