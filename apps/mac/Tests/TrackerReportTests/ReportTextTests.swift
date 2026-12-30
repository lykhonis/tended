import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@testable import TrackerReport

/// Names and titles come from sessions and can hold anything.
@Suite struct ReportTextTests {
  private static let joiner: Unicode.Scalar = "\u{2060}"

  private func report(client: String = "Client A", project: String = "Website", titles: [String]) -> ReportInput {
    let lines = [
      SampleReport.line(
        project: "website",
        [row(.attention, "1.25", rate("80"), money("100")), row(.agent, "0.5", rate("80"), money("40"))],
        titles: titles),
      SampleReport.line(on: "2026-01-06", [row(.attention, "0.25", rate("80"), money("20"))], titles: ["Next"]),
    ]
    return SampleReport.report(client: client, to: "2026-01-06", lines, projects: ["website": project])
  }

  private func markdown(_ report: ReportInput, _ locale: String = "en_US") throws -> ParsedMarkdown {
    try ParsedMarkdown(ReportRenderer.render(report, format: .markdown(Locale(identifier: locale))))
  }

  private func scalars(_ text: String) -> [Unicode.Scalar] { Array(text.unicodeScalars) }

  /// The title, how it reads in Markdown without the word joiners that break links, and its field in the CSV.
  @Test(arguments: [
    ("Plain title", "Plain title", "Plain title"),
    ("a | b", "a | b", "a | b"),
    ("a\\|b\\", "a\\|b\\", "a\\|b\\"),
    ("one\ntwo\r\nthree\u{2028}four\u{85}five", "one two three four five", "one two three four five"),
    ("tab\tnull\u{0}escape\u{1B}[31m", "tab null escape [31m", "tab null escape [31m"),
    ("  many \u{A0}  spaces  ", "many spaces", "many spaces"),
    ("\u{202E}gnp.exe\u{2066}x\u{200F}\u{61C}", "gnp.exex", "gnp.exex"),
    ("zero\u{200B}width\u{FEFF}", "zerowidth", "zerowidth"),
    ("👩‍💻 ❤️", "👩‍💻 ❤️", "👩‍💻 ❤️"),
    ("<b>bold</b> <!-- x --> &amp;", "<b>bold</b> <!-- x --> &amp;", "<b>bold</b> <!-- x --> &amp;"),
    ("[x](https://example.com)", "[x](https://example.com)", "[x](https://example.com)"),
    ("![x](https://example.com/x.png)", "![x](https://example.com/x.png)", "![x](https://example.com/x.png)"),
    (
      "https://example.com HTTP://EXAMPLE.COM", "https://example.com HTTP://EXAMPLE.COM",
      "https://example.com HTTP://EXAMPLE.COM"
    ),
    ("www.example.com or WWW.example.com", "www.example.com or WWW.example.com", "www.example.com or WWW.example.com"),
    ("mail a@example.com", "mail a@example.com", "mail a@example.com"),
    ("*a* _b_ ~~c~~ `d` **e**", "*a* _b_ ~~c~~ `d` **e**", "*a* _b_ ~~c~~ `d` **e**"),
    ("# Heading", "# Heading", "# Heading"),
    ("> quote", "> quote", "> quote"),
    ("- item", "- item", "'- item"),
    ("+ item", "+ item", "'+ item"),
    ("---", "---", "'---"),
    ("1. first", "1. first", "1. first"),
    ("12) twelfth", "12) twelfth", "12) twelfth"),
    ("```swift", "```swift", "```swift"),
    ("[ ] task", "[ ] task", "[ ] task"),
    ("===", "===", "'==="),
    ("=1+1", "=1+1", "'=1+1"),
    ("@SUM(A1)", "@SUM(A1)", "'@SUM(A1)"),
    ("\u{FF1D}1+1", "\u{FF1D}1+1", "'\u{FF1D}1+1"),
    ("\t=1+1", "=1+1", "'=1+1"),
    ("\u{202E}=1+1", "=1+1", "'=1+1"),
    ("\u{200D}=1+1", "\u{200D}=1+1", "\u{200D}'=1+1"),
    ("\"=1+1\"", "\"=1+1\"", "\"'=1+1\""),
    ("=\u{338}1+1", "=\u{338}1+1", "'=\u{338}1+1"),
    ("a;=1+1", "a;=1+1", "a;'=1+1"),
    ("a,\"b\",=1", "a,\"b\",=1", "a,\"b\",=1"),
    ("line,2026-01-05,,attention,99", "line,2026-01-05,,attention,99", "line,2026-01-05,,attention,99"),
    ("2026-01-05", "2026-01-05", "2026-01-05"),
    ("\u{301}|\u{301} accent", "\u{301}|\u{301} accent", "\u{301}|\u{301} accent"),
  ])
  func aTitleIsShownAsText(title: String, inMarkdown: String, inCSV: String) throws {
    let parsed = try markdown(report(titles: [title]))
    try #require(parsed.listItems.count == 2)
    #expect(scalars(parsed.listItems[0]).filter { $0 != Self.joiner } == scalars(inMarkdown))
    #expect(parsed.links.isEmpty)
    #expect(parsed.markup.isEmpty)
    #expect(parsed.blocks == ["table", "heading", "list"])
    let table = try ParsedCSV(ReportRenderer.render(report(titles: [title]), format: .csv))
    #expect(table.records("line").compactMap { $0["sessions"] }.map(scalars) == [inCSV, inCSV, "Next"].map(scalars))
  }

  @Test func aTitleWithNothingToShowKeepsItsPlace() throws {
    #expect(try markdown(report(titles: ["\n", "Real"])).listItems == ["—", "Real", "Next"])
  }

  @Test func aProjectWithoutANameHasItsIdentifier() throws {
    let lines = [SampleReport.line(project: "gone", [row(.attention, "1")])]
    #expect(try markdown(SampleReport.report(lines)).table(0)[1][1] == "gone")
  }

  /// A German day starts with a number and a point, which starts a list.
  @Test func aDayStartsNoList() throws {
    let parsed = try markdown(report(titles: ["Title"]), "de_DE")
    #expect(parsed.blocks == ["table", "heading", "list"])
    #expect(parsed.headings.suffix(2) == ["5. Jan. 2026, Website", "6. Jan. 2026"])
  }

  @Test func aSemicolonInANameMovesNoFigure() throws {
    let data = ReportRenderer.render(report(project: "Shop; attention; 40.00", titles: ["a;b"]), format: .csv)
    let line = try #require(try ParsedCSV(data, separators: [",", ";", "\t"]).records("line").first)
    #expect(line["project"] == "Shop; attention; 40.00")
    #expect(line["hours"] == "1.25")
    #expect(line["amount"] == "100.00")
    #expect(line["sessions"] == "a;b")
  }

  @Test func aTextThatIsNoDayIsShownAsItIs() throws {
    let lines = [SampleReport.line(on: "no|day", [row(.attention, "1")], titles: ["Title"])]
    let shown = SampleReport.report(from: "no|day", to: "2026-02-30", lines)
    let parsed = try markdown(shown)
    #expect(try parsed.table(0)[1][0] == "no|day")
    #expect(parsed.headings.last == "no|day")
    let text = String(
      decoding: ReportRenderer.render(shown, format: .markdown(Locale(identifier: "en_US"))), as: UTF8.self)
    #expect(text.contains("Period: no\\|day to 2026\\-02-30\n"))
  }

  /// Texts put together from the pieces that mean something in either format, as the client, the project and the title.
  @Test(arguments: UInt64(1)...300)
  func noTextChangesAFigureOrTheTable(seed: UInt64) throws {
    let pieces = [
      "|", "\\", "\n", "\r", "\r\n", "\t", "`", "```", "*", "_", "~~", "<", ">", "<br>", "<!--", "-->", "&#124;", "[",
      "]", "](", ")", "(", "!", "#", "-", "---", "+", "=", "@", "1.", ":", "://", "https://", "www.", "example.com",
      "a@b.com", "mailto:", "\"", "\"\"", ",", ";", "'", " ", "    ", "word", "99.99", "\u{0}", "\u{202E}", "\u{2028}",
      "\u{200D}", "\u{301}", "שלום", "\u{85}", "$", "^", "{", "}",
    ]
    var generator = SeededGenerator(seed: seed)
    let text = {
      (1...Int.random(in: 1...12, using: &generator)).compactMap { _ in pieces.randomElement(using: &generator) }
        .joined()
    }
    let hostile = report(client: text(), project: text(), titles: [text(), text()])
    let plain = report(titles: ["One", "Two"])

    for locale in ["en_US", "de_DE"] {
      let (parsed, expected) = (try markdown(hostile, locale), try markdown(plain, locale))
      let withoutProject = { (tables: [[[String]]]) in
        tables.map { $0.map { row in row.count == 6 ? [row[0]] + row[2...] : row } }
      }
      #expect(withoutProject(parsed.tables) == withoutProject(expected.tables))
      #expect(parsed.headings.count == expected.headings.count)
      #expect(parsed.listItems.count == 3)
      #expect(parsed.links.isEmpty)
      #expect(parsed.markup.isEmpty)
      #expect(parsed.blocks == expected.blocks)
    }

    let data = ReportRenderer.render(hostile, format: .csv)
    let (table, expected) = (
      try ParsedCSV(data), try ParsedCSV(ReportRenderer.render(plain, format: .csv))
    )
    let figures = { (table: ParsedCSV) in
      table.records.map { $0.filter { $0.key != "project" && $0.key != "sessions" } }
    }
    #expect(figures(table) == figures(expected))
    // LibreOffice splits at all three unless it is told otherwise.
    #expect(try ParsedCSV(data, separators: [",", ";", "\t"]).records == table.records)
    // Also for a program that splits at every line break.
    #expect(data.split(separator: UInt8(ascii: "\n")).count == expected.records.count + 1)
    for field in table.records.flatMap(\.values) {
      #expect(!["=", "+", "-", "@"].contains(field.unicodeScalars.first))
    }
  }

  @Test func aFieldIsQuotedWhereItMustBe() throws {
    let rows = [
      ["plain", "with space", "semi;colon", ""],
      ["comma, inside", "a \"quote\"", "line\nbreak", "return\rhere"],
      ["both\r\n", "\"", ",\u{301}", "\"\u{301}"],
    ]
    let text = CSVText.table(rows)
    #expect(
      text.hasPrefix(
        "plain,with space,\"semi;colon\",\n\"comma, inside\",\"a \"\"quote\"\"\",\"line\nbreak\",\"return\rhere\"\n"))
    #expect(try ParsedCSV.rows(text) == rows)
  }
}
