/// Pieces of a Markdown text, in which every name and title reads as the text it is.
enum MarkdownText {
  static let none = "—"

  private static let markup = Set("\\`*_{}[]<>&|~#!$".unicodeScalars)
  /// Shows nothing. No Markdown escape stops an address from becoming a link, so one stands inside each.
  private static let wordJoiner: Unicode.Scalar = "\u{2060}"

  static func text(_ text: String) -> String {
    let line = PlainText.line(text)
    guard !line.isEmpty else { return none }
    var escaped = String.UnicodeScalarView()
    var isAtStart = true
    var last: [Unicode.Scalar] = []
    for scalar in line.unicodeScalars {
      // At the start, a dash, a plus, or a number with a point or a parenthesis begins a list.
      let startsList = isAtStart && "-+.)".unicodeScalars.contains(scalar)
      if markup.contains(scalar) || startsList { escaped.append("\\") }
      if isInAddress(scalar, after: last) { escaped.append(wordJoiner) }
      escaped.append(scalar)
      if scalar == "@" { escaped.append(wordJoiner) }
      isAtStart = isAtStart && ("0"..."9").contains(scalar)
      last = last.suffix(2) + [scalar]
    }
    return String(escaped)
  }

  static func row(_ cells: [String]) -> String {
    "|" + cells.map { $0.isEmpty ? " |" : " \($0) |" }.joined()
  }

  /// The columns from `firstFigure` on hold figures, which stand at the right.
  static func table(_ header: [String], firstFigure: Int, _ rows: [[String]]) -> String {
    let alignment = header.indices.map { $0 < firstFigure ? "---" : "---:" }
    return ([header, alignment] + rows).map(row).joined(separator: "\n")
  }

  /// The slash of `://` and the point of `www.`.
  private static func isInAddress(_ scalar: Unicode.Scalar, after last: [Unicode.Scalar]) -> Bool {
    switch scalar {
    case "/": last.last == ":"
    case ".": last.count == 3 && last.allSatisfy { $0 == "w" || $0 == "W" }
    default: false
    }
  }
}
