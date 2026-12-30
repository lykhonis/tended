import Foundation

/// A Markdown report as Foundation's own Markdown parser reads it.
struct ParsedMarkdown {
  private struct Place: Hashable {
    let table: Int
    let row: Int
    let column: Int
  }

  /// The tables with their header row, in order. An empty cell is an empty text.
  let tables: [[[String]]]
  let headings: [String]
  let listItems: [String]
  let links: [URL]
  /// Emphasis, code, HTML and all else that is more than text.
  let markup: [String]
  /// Every kind of block in the text.
  let blocks: Set<String>

  struct NoSuchTable: Error {}

  /// With its header row and at least one more.
  func table(_ place: Int) throws -> [[String]] {
    guard tables.indices.contains(place), tables[place].count > 1 else { throw NoSuchTable() }
    return tables[place]
  }

  init(_ data: Data) throws {
    let text = try AttributedString(
      markdown: data, options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .full))
    var cells: [Place: String] = [:]
    var (headings, items): ([Int: String], [Int: String]) = ([:], [:])
    var (links, markup, blocks): ([URL], [String], Set<String>) = ([], [], [])
    for run in text.runs {
      let part = String(String.UnicodeScalarView(text.unicodeScalars[run.range]))
      if let link = run.link { links.append(link) }
      if run.inlinePresentationIntent != nil || run.imageURL != nil { markup.append(part) }
      let components = run.presentationIntent?.components ?? []
      var (table, row, column): (Int?, Int, Int?) = (nil, 0, nil)
      for component in components {
        switch component.kind {
        case .table:
          table = component.identity
          blocks.insert("table")
        case .tableHeaderRow: row = 0
        case .tableRow(let index): row = index
        case .tableCell(let index): column = index
        case .header:
          headings[component.identity, default: ""] += part
          blocks.insert("heading")
        case .listItem: items[component.identity, default: ""] += part
        case .unorderedList: blocks.insert("list")
        case .paragraph: break
        default: blocks.insert("\(component.kind)")
        }
      }
      if let table, let column { cells[Place(table: table, row: row, column: column), default: ""] += part }
    }
    tables = Dictionary(grouping: cells.keys, by: \.table).sorted { $0.key < $1.key }.map { table, places in
      let columns = (places.map(\.column).max() ?? 0) + 1
      return (0...(places.map(\.row).max() ?? 0)).map { row in
        (0..<columns).map { cells[Place(table: table, row: row, column: $0)] ?? "" }
      }
    }
    self.headings = headings.sorted { $0.key < $1.key }.map(\.value)
    listItems = items.sorted { $0.key < $1.key }.map(\.value)
    self.links = links
    self.markup = markup
    self.blocks = blocks
  }
}

/// A CSV text read by the rules of RFC 4180, one scalar after the other.
struct ParsedCSV {
  enum Problem: Error { case quoteInPlainField, textAfterQuote, openQuote, unevenRows, noLastLineBreak }

  let header: [String]
  let records: [[String: String]]

  init(_ data: Data, separators: Set<Unicode.Scalar> = [","]) throws {
    let rows = try Self.rows(String(decoding: data, as: UTF8.self), separators: separators)
    header = rows.first ?? []
    guard rows.allSatisfy({ [header] in $0.count == header.count }) else { throw Problem.unevenRows }
    records = rows.dropFirst().map { [header] in Dictionary(uniqueKeysWithValues: zip(header, $0)) }
  }

  func records(_ kind: String) -> [[String: String]] { records.filter { $0["record"] == kind } }

  static func rows(_ text: String, separators: Set<Unicode.Scalar> = [","]) throws -> [[String]] {
    var rows: [[String]] = []
    var row: [String] = []
    var field = String.UnicodeScalarView()
    var (isQuoted, wasQuoted) = (false, false)
    let scalars = Array(text.unicodeScalars)
    var place = 0
    while place < scalars.count {
      let scalar = scalars[place]
      let next = place + 1 < scalars.count ? scalars[place + 1] : nil
      place += 1
      switch scalar {
      case "\"" where isQuoted && next == "\"":
        field.append(scalar)
        place += 1
      case "\"" where isQuoted: (isQuoted, wasQuoted) = (false, true)
      case _ where isQuoted: field.append(scalar)
      case _ where separators.contains(scalar) || scalar == "\n":
        row.append(String(field))
        (field, wasQuoted) = (String.UnicodeScalarView(), false)
        if scalar == "\n" {
          rows.append(row)
          row = []
        }
      case _ where wasQuoted: throw Problem.textAfterQuote
      case "\"":
        guard field.isEmpty else { throw Problem.quoteInPlainField }
        isQuoted = true
      default: field.append(scalar)
      }
    }
    guard !isQuoted else { throw Problem.openQuote }
    guard row.isEmpty, field.isEmpty, !wasQuoted else { throw Problem.noLastLineBreak }
    return rows
  }
}

/// The figure in a text of the locale, without its currency and grouping; nil without a digit.
func figure(_ text: String, in locale: Locale) -> Decimal? {
  let digits = text.compactMap { character -> String? in
    if character.isASCII, character.isNumber { return String(character) }
    return String(character) == locale.decimalSeparator ? "." : nil
  }
  return Decimal(string: digits.joined())
}
