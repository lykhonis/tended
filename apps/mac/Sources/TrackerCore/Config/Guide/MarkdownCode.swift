/// Text shown as code in Markdown, whatever characters it has.
enum MarkdownCode {
  /// On one line, so a line break is shown as its code.
  static func inline(_ text: String) -> String {
    let text = RefusedCharacters.escaped(text)
    let marks = String(repeating: "`", count: longestRun(in: text) + 1)
    let space = text.hasPrefix("`") || text.hasSuffix("`") ? " " : ""
    return marks + space + text + space + marks
  }

  /// A block that keeps every character.
  static func block(_ text: String, language: String) -> String {
    let marks = String(repeating: "`", count: max(3, longestRun(in: text) + 1))
    return "\(marks)\(language)\n\(text)\n\(marks)"
  }

  /// Of backticks, by Unicode scalar, because a combining mark makes another `Character` of one.
  private static func longestRun(in text: String) -> Int {
    text.unicodeScalars.split { $0 != "`" }.map(\.count).max() ?? 0
  }
}
