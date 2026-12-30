/// An issue with the place of its value. The text of its path is made only when it is reported, because a small file
/// can have thousands of issues below names of any length.
public struct FoundIssue: Sendable {
  public let code: ConfigIssueCode
  /// The keys and the numbers of the items that lead to the value.
  public let place: [String]
  public let mark: SourceMark?
  /// Holds no text of the file, because it is reported as it is.
  public let detail: String

  public init(code: ConfigIssueCode, place: [String], mark: SourceMark?, detail: String) {
    self.code = code
    self.place = place
    self.mark = mark
    self.detail = detail
  }
}

extension ConfigIssue {
  private static let mostReported = 100
  private static let longestPart = 200

  /// The first issues in the order of the file. When there are more, the last one says how many.
  public static func reported(_ found: [FoundIssue]) -> [ConfigIssue] {
    let left = found.count - mostReported
    let issues = found.sorted { SourceMark.isBefore($0.mark, $1.mark) }.prefix(mostReported)
    return issues.enumerated().map { index, issue in
      let more = left > 0 && index == mostReported - 1 ? " \(left) more errors are not listed." : ""
      return ConfigIssue(
        code: issue.code, path: Config.path(issue.place.map(shown)), mark: issue.mark, detail: issue.detail + more)
    }
  }

  private static func shown(_ part: String) -> String {
    let start = part.unicodeScalars.prefix(longestPart).reduce(into: "") { $0 += shown($1) }
    return part.isLonger(than: longestPart) ? start + "…" : start
  }

  /// A backslash is doubled, so that a code that somebody typed is not taken for the character.
  private static func shown(_ scalar: Unicode.Scalar) -> String {
    switch scalar {
    case "\\": "\\\\"
    case "\u{E0000}"..."\u{E007F}": RefusedCharacters.code(scalar.value)
    default: RefusedCharacters.contains(scalar) ? RefusedCharacters.code(scalar.value) : String(scalar)
    }
  }
}

extension SourceMark {
  /// The order of the file. What has no place comes last.
  static func isBefore(_ left: SourceMark?, _ right: SourceMark?) -> Bool {
    guard let left, let right else { return left != nil && right == nil }
    return (left.line, left.column) < (right.line, right.column)
  }
}
