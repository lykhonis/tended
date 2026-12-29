import Foundation
import TrackerCore

public enum TreeResult: Sendable, Equatable {
  case tree(ConfigTree)
  /// At least one, as `ConfigIssue.reported` gives them.
  case issues([ConfigIssue])
}

/// The only code that knows YAML. It hands every value over as its characters and leaves every rule about them to
/// `Config`.
public enum YAMLConfigCodec {
  private static let mostBytes = 256 * 1_024
  private static let mostTagNames = 1_000

  /// Reads a file that anybody may have written. A text in quotes, or after `|` or `>`, counts as quoted.
  public static func read(_ data: Data) -> TreeResult {
    switch tree(of: data) {
    case .success(let tree): .tree(tree)
    case .failure(let refusal): .issues(ConfigIssue.reported(refusal.issues))
    }
  }

  private static func tree(of data: Data) -> Result<ConfigTree, Refusal> {
    guard data.count <= mostBytes else {
      return .failure(
        Refusal(.tooLarge, SourceMark(line: 1, column: 1), "The file is larger than \(mostBytes / 1_024) KB."))
    }
    return SourceText.checked(data).flatMap { text in
      let places = tagNames(in: text.scalars)
      if let first = places.first, places.count > mostTagNames {
        let mark = SourceText.mark(after: text.scalars[..<first])
        return .failure(Refusal(.tagNotAllowed, mark, ConfigTreeBuilder.noTags))
      }
      return ConfigTreeBuilder.tree(of: text)
    }
  }

  /// The lines that begin with `%TAG`. libyaml compares the name in each with all before it, and tells of none until it
  /// has read them all: 20,000 take it almost a second.
  private static func tagNames(in scalars: [Unicode.Scalar]) -> [Int] {
    scalars.indices.filter { index in
      scalars[index] == "%" && (index == 0 || scalars[index - 1] == "\n" || scalars[index - 1] == "\r")
        && scalars[index...].starts(with: "%TAG".unicodeScalars)
    }
  }
}
