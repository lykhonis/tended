/// The name of a spool file, `<part>-<process id>-<instance id>.<start time>.jsonl`, as the plugin writes it.
public struct SpoolFileName: Sendable, Equatable {
  public enum Part: String, Sendable {
    case server
    case terminal = "tui"
  }

  public let text: String
  /// One start of one plugin part. Its files differ only in their start time.
  public let writer: String
  public let part: Part
  public let processID: Int32
  /// When the writer started this file, in milliseconds since 1970 in UTC.
  public let startedAt: Int64

  /// `nil` for a name the plugin would not write.
  public init?(_ text: String) {
    let format = /((server|tui)-([1-9][0-9]*)-[0-9a-f]{12})\.([1-9][0-9]*)\.jsonl/
    guard let match = text.wholeMatch(of: format), let part = Part(rawValue: String(match.output.2)),
      let processID = Int32(match.output.3), let startedAt = Int64(match.output.4)
    else { return nil }
    self.text = text
    self.writer = String(match.output.1)
    self.part = part
    self.processID = processID
    self.startedAt = startedAt
  }
}
