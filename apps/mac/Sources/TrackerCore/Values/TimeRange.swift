/// Milliseconds since 1970 in UTC, with the start included and the end excluded.
public struct TimeRange: Sendable, Equatable, Codable {
  /// The keys of saved reports. A saved report is never rewritten, so they never change.
  private enum CodingKeys: String, CodingKey {
    case start = "start"
    case end = "end"
  }

  public let start: Int64
  public let end: Int64

  public init(start: Int64, end: Int64) {
    self.start = start
    self.end = end
  }
}
