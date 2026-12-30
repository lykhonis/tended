import Foundation
import TrackerCore

/// The characters of the file, after a check that every program sees the same lines in them.
struct SourceText {
  let bytes: [UInt8]
  let scalars: [Unicode.Scalar]

  /// The byte order mark that some editors put first is left out.
  static func checked(_ data: Data) -> Result<SourceText, Refusal> {
    let bytes = Array(data.starts(with: byteOrderMark) ? data.dropFirst(byteOrderMark.count) : data)
    var rest = bytes.makeIterator()
    var scalars: [Unicode.Scalar] = []
    var decoder = UTF8()
    while true {
      switch decoder.decode(&rest) {
      case .scalarValue(let scalar):
        if let name = hiddenLineEnd(scalar) {
          let detail = "The character \(name) ends a line in YAML, but not in many editors. Remove it."
          return .failure(Refusal(.syntax, mark(after: scalars), detail))
        }
        scalars.append(scalar)
      case .emptyInput:
        if let place = loneCarriageReturn(in: scalars) {
          let detail = """
            The character U+000D (carriage return) without a line feed ends a line in YAML, but not in many editors. \
            Remove it, or put a line feed in its place.
            """
          return .failure(Refusal(.syntax, mark(after: scalars[..<place]), detail))
        }
        return .success(SourceText(bytes: bytes, scalars: scalars))
      case .error:
        return .failure(Refusal(.syntax, mark(after: scalars), "The file must be UTF-8 text."))
      }
    }
  }

  /// The place that follows these characters. A line ends at LF, CR or both together, as in libyaml.
  static func mark(after scalars: some Collection<Unicode.Scalar>) -> SourceMark {
    var (line, column) = (1, 1)
    var previous: Unicode.Scalar?
    for scalar in scalars {
      if scalar == "\n" || scalar == "\r" {
        line += scalar == "\n" && previous == "\r" ? 0 : 1
        column = 1
      } else {
        column += 1
      }
      previous = scalar
    }
    return SourceMark(line: line, column: column)
  }

  /// The first one in a text that has line feeds too. A text whose lines all end with it looks the same everywhere.
  private static func loneCarriageReturn(in scalars: [Unicode.Scalar]) -> Int? {
    guard scalars.contains("\n") else { return nil }
    return scalars.indices.first { index in
      scalars[index] == "\r" && (index + 1 == scalars.count || scalars[index + 1] != "\n")
    }
  }

  private static func hiddenLineEnd(_ scalar: Unicode.Scalar) -> String? {
    switch scalar {
    case "\u{85}": "U+0085 (next line)"
    case "\u{2028}": "U+2028 (line separator)"
    case "\u{2029}": "U+2029 (paragraph separator)"
    default: nil
    }
  }

  private static let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]
}
