import Foundation
import Testing
import TrackerConfig
import TrackerCore

/// What becomes of the characters of a file, and where each value is.
@Suite struct TreeTests {
  @Test func everyKeyAndValueHasItsPlace() throws {
    let text = """
      # a comment
      a: 1
      b:
        - x: "no" # another
          y:
        - z
      c: {d: [e]}
      """
    let expected = ConfigTree.map(
      [
        entry("a", mark(2, 1), .scalar("1", quoted: false, mark(2, 4))),
        entry(
          "b", mark(3, 1),
          .list(
            [
              .map(
                [
                  entry("x", mark(4, 5), .scalar("no", quoted: true, mark(4, 8))),
                  entry("y", mark(5, 5), .scalar("", quoted: false, mark(5, 7))),
                ], mark(4, 5)),
              .scalar("z", quoted: false, mark(6, 5)),
            ], mark(4, 3))),
        entry(
          "c", mark(7, 1),
          .map(
            [entry("d", mark(7, 5), .list([.scalar("e", quoted: false, mark(7, 9))], mark(7, 8)))], mark(7, 4))),
      ], mark(2, 1))
    #expect(try tree(read(text)) == expected)
  }

  @Test(arguments: [
    ("1", "1", false), ("1e3", "1e3", false), ("0x1F", "0x1F", false), ("~", "~", false), ("null", "null", false),
    ("NO", "NO", false), ("2026-12-29", "2026-12-29", false), ("=", "=", false), ("<<", "<<", false),
    ("1_000", "1_000", false), ("a:b#c", "a:b#c", false), ("a # b", "a", false),
    ("'1'", "1", true), ("'it''s'", "it's", true), ("\"1\"", "1", true), ("\"\"", "", true),
    ("\"a\\tb\\u00e9\\U0001F600\"", "a\tb\u{e9}\u{1F600}", true), ("\" a \"", " a ", true),
    ("e\u{301}", "e\u{301}", false), ("\"\u{FEFF}a\"", "\u{FEFF}a", true),
  ])
  func aScalarKeepsItsCharacters(written: String, characters: String, quoted: Bool) throws {
    let value = try value(of: "a: \(written)")
    #expect(value == .scalar(characters, quoted: quoted, mark(1, 4)))
    guard case .scalar(let text, _, _) = value else { return }
    #expect(text.unicodeScalars.elementsEqual(characters.unicodeScalars))
  }

  @Test(arguments: [
    ("a: |\n  b\n  c\n", "b\nc\n"), ("a: |-\n  b\n  c\n", "b\nc"), ("a: >\n  b\n  c\n\n  d\n", "b c\nd\n"),
    ("a: >-\n  1\n", "1"),
  ])
  func aBlockScalarCountsAsQuoted(text: String, characters: String) throws {
    #expect(try value(of: text) == .scalar(characters, quoted: true, mark(1, 4)))
  }

  @Test(arguments: [("a: b\n  c\n", false), ("a: \"b\n  c\"\n", true), ("a: 'b\n\n  c'\n", true)])
  func linesOfOneScalarAreJoined(text: String, quoted: Bool) throws {
    let joined = text.contains("\n\n") ? "b\nc" : "b c"
    #expect(try value(of: text) == .scalar(joined, quoted: quoted, mark(1, 4)))
  }

  @Test(arguments: ["\n", "\r\n", "\r"])
  func everyLineEndIsOneLine(lineEnd: String) throws {
    let text = ["a: 1", "", "# c", "b: \"x\"", ""].joined(separator: lineEnd)
    let expected = ConfigTree.map(
      [
        entry("a", mark(1, 1), .scalar("1", quoted: false, mark(1, 4))),
        entry("b", mark(4, 1), .scalar("x", quoted: true, mark(4, 4))),
      ], mark(1, 1))
    #expect(try tree(read(text)) == expected)
  }

  @Test func aByteOrderMarkAtTheStartIsNoPartOfTheText() throws {
    #expect(try tree(read("\u{FEFF}a: 1")) == tree(read("a: 1")))
    #expect(issues(read("\u{FEFF}a: !x 1")).map(\.mark) == [mark(1, 4)])
  }

  @Test func aTabMaySeparateButNotIndent() throws {
    #expect(try value(of: "a:\t1\t# c") == .scalar("1", quoted: false, mark(1, 4)))
    let found = issues(read("a:\n\tb: 1"))
    #expect(found.map(\.code) == [.syntax])
    #expect(found.map(\.mark) == [mark(2, 1)])
  }

  @Test func columnsCountUnicodeScalars() throws {
    let list = try value(of: "a: [\"ü👩‍💻\", b]")
    #expect(
      list
        == .list(
          [.scalar("ü👩‍💻", quoted: true, mark(1, 5)), .scalar("b", quoted: false, mark(1, 13))], mark(1, 4)))
  }

  @Test func aTopThatIsNoMapIsHandedOver() throws {
    #expect(try tree(read("a")) == .scalar("a", quoted: false, mark(1, 1)))
    #expect(try tree(read("- a")) == .list([.scalar("a", quoted: false, mark(1, 3))], mark(1, 1)))
    #expect(try tree(read("---\na\n...\n")) == .scalar("a", quoted: false, mark(2, 1)))
  }

  @Test func keysKeepTheirCharactersAndOrder() throws {
    guard case .map(let entries, _) = try tree(read("\"b\": 1\n1: 2\n<<: 3\n? a\n: 4\n")) else {
      Issue.record("no map")
      return
    }
    #expect(entries.map(\.key) == ["b", "1", "<<", "a"])
    #expect(entries.map(\.keyMark) == [mark(1, 1), mark(2, 1), mark(3, 1), mark(4, 3)])
  }

  /// Quotes and brackets that open nothing.
  @Test(arguments: [
    """
    # don't [ {
    - id: client-NUMBER # "[
      name: Client's "[NUMBER"
      note: it goes on
        "here [ {
      text: |
        [ { "
      folders: [/work/a, "/work/[NUMBER"]
      <<: '[ {'

    """,
    """
    - {
        "id": "client-NUMBER",
        "name": "Client [ \\"NUMBER\\" {",
        "folders": [
          { "path": "/work/[slug]/NUMBER" }, { "path": "/work/{" }
        ]
      }

    """,
  ])
  func aLongFileWithBracketsAndQuotesIsRead(client: String) throws {
    let text = (1...500).map { client.replacingOccurrences(of: "NUMBER", with: String($0)) }.joined()
    guard case .list(let items, _) = try tree(read(text)) else {
      Issue.record("no list")
      return
    }
    #expect(items.count == 500)
  }

  private func value(of text: String) throws -> ConfigTree? {
    guard case .map(let entries, _) = try tree(read(text)) else { return nil }
    return entries.first?.value
  }

  private func entry(_ key: String, _ keyMark: SourceMark, _ value: ConfigTree) -> ConfigTreeEntry {
    ConfigTreeEntry(key: key, keyMark: keyMark, value: value)
  }
}
