import TrackerCore

/// Turns block style YAML into the tree the reader takes, with the line and column of every key and value. It knows
/// maps, lists, plain and double quoted scalars and comment lines, and fails on everything else.
struct SampleYAML {
  struct NotUnderstood: Error {
    let line: Int
  }

  private struct Line {
    let number: Int
    let indent: Int
    let text: String

    var isItem: Bool { text == "-" || text.hasPrefix("- ") }
    var mark: SourceMark { SourceMark(line: number, column: indent + 1) }

    /// The part after the first `length` characters and the spaces that follow them.
    func rest(after length: Int) -> Line {
      let rest = text.dropFirst(length)
      let spaces = rest.prefix { $0 == " " }.count
      return Line(number: number, indent: indent + length + spaces, text: String(rest.dropFirst(spaces)))
    }

    var key: String? {
      guard !text.hasPrefix("\"") else { return nil }
      if let end = text.firstRange(of: ": ")?.lowerBound { return String(text[..<end]) }
      return text.hasSuffix(":") ? String(text.dropLast()) : nil
    }
  }

  private var lines: [Line]

  static func tree(_ text: String) throws -> ConfigTree {
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().map { index, line in
      let indent = line.prefix { $0 == " " }.count
      return Line(number: index + 1, indent: indent, text: String(line.dropFirst(indent)))
    }
    var parser = SampleYAML(lines: lines.filter { !$0.text.isEmpty && !$0.text.hasPrefix("#") })
    let tree = try parser.block()
    if let left = parser.lines.first { throw NotUnderstood(line: left.number) }
    return tree
  }

  private mutating func block() throws -> ConfigTree {
    guard let first = lines.first else { return .scalar("", quoted: false, SourceMark(line: 1, column: 1)) }
    if first.isItem { return try list(first) }
    if first.key != nil { return try map(first) }
    return try scalar(lines.removeFirst())
  }

  private mutating func list(_ first: Line) throws -> ConfigTree {
    var items: [ConfigTree] = []
    while let line = lines.first, line.indent == first.indent, line.isItem {
      lines[0] = line.rest(after: 1)
      items.append(try block())
    }
    return .list(items, first.mark)
  }

  private mutating func map(_ first: Line) throws -> ConfigTree {
    var entries: [ConfigTreeEntry] = []
    while let line = lines.first, line.indent == first.indent, !line.isItem {
      guard let key = line.key else { throw NotUnderstood(line: line.number) }
      lines.removeFirst()
      let rest = line.rest(after: key.count + 1)
      entries.append(ConfigTreeEntry(key: key, keyMark: line.mark, value: try value(rest, below: line)))
    }
    return .map(entries, first.mark)
  }

  private mutating func value(_ rest: Line, below line: Line) throws -> ConfigTree {
    guard rest.text.isEmpty else { return try scalar(rest) }
    guard let next = lines.first, next.indent > line.indent || (next.indent == line.indent && next.isItem) else {
      return .scalar("", quoted: false, rest.mark)
    }
    return try block()
  }

  private func scalar(_ line: Line) throws -> ConfigTree {
    guard line.text.hasPrefix("\"") else {
      let isPlain =
        !line.text.contains(": ") && !line.text.contains(" #") && !"[]{}&*!|>'%@`".contains(line.text.prefix(1))
      guard isPlain || line.text.isEmpty else { throw NotUnderstood(line: line.number) }
      return .scalar(line.text, quoted: false, line.mark)
    }
    let inside = line.text.dropFirst().dropLast()
    guard line.text.count > 1, line.text.hasSuffix("\""), !inside.contains("\""), !inside.contains("\\") else {
      throw NotUnderstood(line: line.number)
    }
    return .scalar(String(inside), quoted: true, line.mark)
  }
}

/// The document, or a recorded failure with the issues.
func readDocument(_ tree: ConfigTree, current: ConfigDocument = Config.empty) throws -> ConfigDocument {
  switch Config.read(tree, current: current) {
  case .document(let document): return document
  case .issues(let issues): throw UnexpectedIssues(issues: issues)
  }
}

struct UnexpectedIssues: Error {
  let issues: [ConfigIssue]
}

func readIssues(_ tree: ConfigTree, current: ConfigDocument = Config.empty) -> [ConfigIssue] {
  switch Config.read(tree, current: current) {
  case .document: []
  case .issues(let issues): issues
  }
}
