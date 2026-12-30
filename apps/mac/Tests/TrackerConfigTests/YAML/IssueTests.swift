import Foundation
import Testing
import TrackerConfig
import TrackerCore

@Suite struct IssueTests {
  @Test(arguments: [
    ("a: [\"ü👩‍💻\", \"b\" \"c\"]", mark(1, 17)), ("a: b: c", mark(1, 5)), ("a: \"\\q\"", mark(1, 5)),
    ("a: 1\n b: 2", mark(2, 3)), ("a: @b", mark(1, 4)), ("ü: \u{7}", mark(1, 4)), ("a: 1\r\nü\r\nb: \u{0}", mark(3, 4)),
    ("a: \u{FFFF}", mark(1, 4)),
  ])
  func whatYAMLDoesNotAllowHasItsPlace(text: String, place: SourceMark) {
    let found = issues(read(text))
    #expect(found.map(\.code) == [.syntax])
    #expect(found.map(\.mark) == [place])
    #expect(found.allSatisfy { $0.path.isEmpty && $0.detail.hasSuffix(".") })
  }

  /// Many editors show them inside a line, so the owner would not see that a comment ends there.
  @Test(arguments: [
    ("# old rate was\u{2028}    rate: \"900\"\na: 1", mark(1, 15), "U+2028"), ("a: \"ü\u{85}\"", mark(1, 6), "U+0085"),
    ("a: |\r\n  b\r\n  c\u{2029}", mark(3, 4), "U+2029"), ("a: 1\n\u{85}", mark(2, 1), "U+0085"),
    ("\u{FEFF}\u{2028}", mark(1, 1), "U+2028"),
  ])
  func aHiddenLineEndIsNotAllowed(text: String, place: SourceMark, name: String) {
    let found = issues(read(text))
    #expect(found.map(\.code) == [.syntax])
    #expect(found.map(\.mark) == [place])
    #expect(found.first?.detail.contains(name) == true)
  }

  /// Many tools show no line end there, so the owner would see one comment and not that a value follows it.
  @Test(arguments: [
    ("# old rate was\rrate: \"900\"\na: 1", mark(1, 15)), ("a: 1\nb: 2\r", mark(2, 5)),
    ("a: 1\r\nb: 2\rc: 3\r\n", mark(2, 5)),
    ("a: 1\n\rb: 2", mark(2, 1)), ("a: 1\r\r\nb: 2", mark(1, 5)), ("a: \"b\rc\"\n", mark(1, 6)),
    ("a: 1\rb: 2\rc: 3\n", mark(1, 5)), ("\u{FEFF}\r\n\r", mark(2, 1)),
  ])
  func aLoneCarriageReturnBesideLineFeedsIsNotAllowed(text: String, place: SourceMark) {
    let found = issues(read(text))
    #expect(found.map(\.code) == [.syntax])
    #expect(found.map(\.mark) == [place])
    #expect(found.first?.detail.contains("carriage return") == true)
  }

  @Test(arguments: ["a: 1\rb: 2\r", "a: 1\r\nb: 2\r\n", "a: 1\nb: 2\n", "a: 1\r", "a: \"b\\rc\"\nb: 2\n"])
  func oneKindOfLineEndIsRead(text: String) throws {
    _ = try tree(read(text))
  }

  @Test func whatWasFoundBeforeASyntaxErrorIsToldToo() {
    let found = issues(read("a: !x 1\na: 2\nb: \"c"))
    #expect(found.map(\.code) == [.tagNotAllowed, .duplicateKey, .syntax])
    #expect(found.map(\.mark) == [mark(1, 4), mark(2, 1), mark(3, 6)])
  }

  @Test func anOpenQuoteNamesTheLineItBeginsIn() throws {
    let issue = try #require(issues(read("a: 1\nb: \"x\nc: 1\n")).first)
    #expect(issue.mark == mark(4, 1))
    #expect(issue.detail.contains("in line 2"))
  }

  @Test(arguments: [
    ([0x61, 0x3A, 0x20, 0xFF], mark(1, 4)), ([0x0A, 0xC3, 0xBC, 0xC3], mark(2, 2)),
    ([0xFF, 0xFE, 0x61, 0x00], mark(1, 1)), ([0x61, 0x0D, 0x0A, 0xED, 0xA0, 0x80], mark(2, 1)),
    ([0xEF, 0xBB, 0xBF, 0x61, 0xEF, 0xBF], mark(1, 2)),
  ])
  func aFileThatIsNotUTF8HasThePlaceOfItsFirstWrongByte(bytes: [UInt8], place: SourceMark) {
    let found = issues(YAMLConfigCodec.read(Data(bytes)))
    #expect(found.map(\.code) == [.syntax])
    #expect(found.map(\.mark) == [place])
  }

  @Test(arguments: [
    ("", mark(1, 1)), ("# only a comment\n", mark(1, 1)), ("a: 1\n---\nb: 1\n", mark(2, 1)),
    ("a: 1\n...\n--- b", mark(3, 1)), ("---\n---\n", mark(2, 1)),
  ])
  func aFileHasOneDocument(text: String, place: SourceMark) {
    let found = issues(read(text))
    #expect(found.map(\.code) == [.notOneDocument])
    #expect(found.map(\.mark) == [place])
  }

  @Test(arguments: [
    ("a: !!str 1", mark(1, 4)), ("a: !!int \"1\"", mark(1, 4)), ("a: !x 1", mark(1, 4)), ("a: ! 1", mark(1, 4)),
    ("a: ! \"1\"", mark(1, 4)), ("a: !", mark(1, 4)), ("a: ! {}", mark(1, 4)),
    ("a: ! [b]", mark(1, 4)), ("! a: 1", mark(1, 1)),
    ("\"ü👩‍💻\": !x 1", mark(1, 9)), ("a: !<b> 1", mark(1, 4)), ("a: !!null", mark(1, 4)), ("a: !!seq [b]", mark(1, 4)),
    ("!!str a: 1", mark(1, 1)), ("!!map\na: 1", mark(1, 1)), ("- !!map {b: 1}", mark(1, 3)),
    ("%TAG ! b\n---\na: 1", mark(1, 1)), ("%TAG !a! b\n---\na: !a!b 1", mark(1, 1)),
  ])
  func aTagIsNotAllowed(text: String, place: SourceMark) {
    let found = issues(read(text))
    #expect(found.map(\.code) == [.tagNotAllowed])
    #expect(found.map(\.mark) == [place])
  }

  @Test(arguments: ["a: &b !x 1", "a: !x &b 1", "a: &b !!str 1", "a: &b\n  # c\n  !!map {}"])
  func aTagBesideAnAnchorIsNotAllowed(text: String) {
    let found = issues(read(text))
    #expect(found.map(\.code) == [.aliasNotAllowed, .tagNotAllowed])
    #expect(found.map(\.mark) == [mark(1, 4), mark(1, 4)])
  }

  @Test(arguments: [
    ("a: &b 1", [mark(1, 4)], ["/a"]), ("a: &b\n  c: 1", [mark(1, 4)], ["/a"]), ("a: &b [1]", [mark(1, 4)], ["/a"]),
    ("&b a: 1", [mark(1, 1)], ["/a"]), ("&b\na: 1", [mark(1, 1)], [""]), ("a: &b", [mark(1, 4)], ["/a"]),
    ("a: [&b c: 1]", [mark(1, 5)], ["/a/0/c"]), ("a: *b", [mark(1, 4)], ["/a"]), ("*b : 1", [mark(1, 1)], ["/*b"]),
    ("a: &b 1\nc: *b", [mark(1, 4), mark(2, 4)], ["/a", "/c"]),
    ("a: &b [c]\n? *b\n: [*b]", [mark(1, 4), mark(2, 3), mark(3, 4)], ["/a", "/*b", "/*b/0"]),
    ("*b : 1\n*b : 2", [mark(1, 1), mark(2, 1)], ["/*b", "/*b"]),
  ])
  func anchorsAndAliasesAreNotAllowed(text: String, places: [SourceMark], paths: [String]) {
    let found = issues(read(text))
    #expect(Set(found.map(\.code)) == [.aliasNotAllowed])
    #expect(found.map(\.mark) == places)
    #expect(found.map(\.path) == paths)
  }

  /// Both the key and its value are empty, and YAML gives them the same place.
  @Test(arguments: [("settings: {? }", mark(2, 14)), ("clients: [? ]", mark(2, 13))])
  func anEmptyKeyWithoutAValueIsNoAlias(line: String, place: SourceMark) {
    let found = allIssues(read("version: 1\n\(line)"))
    #expect(found.filter { $0.code == .unknownKey }.map(\.mark) == [place])
    #expect(!found.contains { $0.code == .aliasNotAllowed })
  }

  @Test(arguments: [("? [a]\n: 1", mark(1, 3)), ("a:\n  {b: 1}: 1", mark(2, 3)), ("? - a\n: 1", mark(1, 3))])
  func aKeyIsText(text: String, place: SourceMark) {
    let found = issues(read(text))
    #expect(found.map(\.code) == [.syntax])
    #expect(found.map(\.mark) == [place])
  }

  @Test(arguments: [
    ("a: 1\nb: 2\na: 3", mark(3, 1), "/a", 1), ("a: 1\n\"a\": 2", mark(2, 1), "/a", 1),
    ("1: a\n'1': b", mark(2, 1), "/1", 1), ("a:\n  - {b: 1, b: 2}", mark(2, 12), "/a/0/b", 2),
    ("\u{e9}: 1\ne\u{301}: 2", mark(2, 1), "/e\u{301}", 1), ("<<: 1\n<<: 2", mark(2, 1), "/<<", 1),
    ("a:\n  b: 1\nc: 2\na: {b: 1}", mark(4, 1), "/a", 1),
  ])
  func aRepeatedKeyHasItsPlaceAndTheLineOfTheEarlier(text: String, place: SourceMark, path: String, line: Int) {
    let found = issues(read(text))
    #expect(found.map(\.code) == [.duplicateKey])
    #expect(found.map(\.mark) == [place])
    #expect(found.map(\.path) == [path])
    #expect(found.first?.detail.contains("in line \(line)") == true)
  }

  @Test func aKeyOfTheLargestLengthIsRead() throws {
    let key = String(repeating: "ü", count: 512)
    _ = try tree(read("? \(key)\n: 1"))
    let found = issues(read("a:\n  ? \(key)k\n  : 1"))
    #expect(found.map(\.code) == [.tooLarge])
    #expect(found.map(\.mark) == [mark(2, 5)])
  }

  @Test func aPathNamesKeysAndNumbers() {
    let found = issues(read("a:\n  - 1\n  - b/c: !x 1\n"))
    #expect(found.map(\.path) == ["/a/1/b~1c"])
  }

  @Test func manyIssuesBelowALongKeyGiveASmallResult() {
    let text = "? \(String(repeating: "k", count: 1_000))\n:\n" + String(repeating: "  - !x\n", count: 19_001)
    let found = issues(read(text))
    #expect(found.count == 100)
    #expect(found.reduce(0) { $0 + $1.path.utf8.count + $1.detail.utf8.count } < 50_000)
    #expect(found.last?.detail.hasSuffix(" 18901 more errors are not listed.") == true)
  }

  @Test func aSizeUpToTheLimitIsRead() throws {
    let text = "a: 1\n#"
    let largest = text + String(repeating: "x", count: 256 * 1024 - text.utf8.count)
    _ = try tree(read(largest))
    let found = issues(read(largest + "x"))
    #expect(found.map(\.code) == [.tooLarge])
    #expect(found.map(\.mark) == [mark(1, 1)])
  }

  @Test(arguments: [true, false])
  func eightLevelsAreRead(isFlow: Bool) throws {
    func text(_ levels: Int) -> String {
      isFlow
        ? String(repeating: "[", count: levels) + "a" + String(repeating: "]", count: levels)
        : String(repeating: "- ", count: levels) + "a"
    }
    _ = try tree(read(text(8)))
    for levels in [9, 17, 900] {
      let found = issues(read(text(levels)))
      #expect(found.map(\.code) == [.tooDeep], "\(levels) levels")
      #expect(found.map(\.mark) == [mark(1, isFlow ? 9 : 17)])
    }
    // libyaml looks far ahead of a bracket that could begin a key, and has a limit of its own.
    #expect(issues(read(text(2_000))).map(\.code) == [isFlow ? .syntax : .tooDeep])
  }

  /// The list and its items are values.
  @Test func twentyThousandValuesAreRead() throws {
    _ = try tree(read(String(repeating: "- a\n", count: 19_999)))
    let found = issues(read(String(repeating: "- a\n", count: 20_000)))
    #expect(found.map(\.code) == [.tooLarge])
    #expect(found.map(\.mark) == [mark(20_000, 3)])
  }
}
