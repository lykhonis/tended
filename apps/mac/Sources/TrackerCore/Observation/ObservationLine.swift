import Foundation

public enum LineResult: Sendable, Equatable {
  case observation(Observation)
  /// Never with the reason `damaged`.
  case skipped(IngestIssueReason)
}

/// Reads one line of a spool file, given without its newline.
public enum ObservationLine {
  private static let version = 1
  private static let maximumBytes = 64 * 1024

  public static func parse(_ line: Data) -> LineResult {
    guard line.count <= maximumBytes else { return .skipped(.oversized) }
    guard isJSON(line) else { return .skipped(.notJSON) }
    do {
      return try JSONDecoder().decode(VersionedLine.self, from: line).result
    } catch {
      return .skipped(.wrongShape)
    }
  }

  // JSONDecoder does not check the text of fields it does not read, and both readers accept UTF-16, which holds zeros.
  private static func isJSON(_ line: Data) -> Bool {
    guard !line.contains(0) else { return false }
    do {
      _ = try JSONSerialization.jsonObject(with: line, options: .fragmentsAllowed)
      return true
    } catch {
      return false
    }
  }

  private struct VersionedLine: Decodable {
    let result: LineResult

    private enum CodingKeys: CodingKey { case v, kind }

    init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      guard try container.decode(Int.self, forKey: .v) == version else {
        result = .skipped(.unsupportedVersion)
        return
      }
      guard ObservationKind(rawValue: try container.decode(String.self, forKey: .kind)) != nil else {
        result = .skipped(.unknownKind)
        return
      }
      result = .observation(try Observation(from: decoder))
    }
  }
}
