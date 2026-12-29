/// Milliseconds since 1970 in UTC, with the start included and the end excluded.
public struct TimeRange: Sendable, Equatable, Codable {
  public let start: Int64
  public let end: Int64

  public init(start: Int64, end: Int64) {
    self.start = start
    self.end = end
  }
}
