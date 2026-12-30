import Foundation
import Testing
import TrackerConfig
import TrackerCore
import TrackerTestSupport

/// Files that would stop, block or fill the app if their keys were compared, their aliases replaced or their levels
/// followed before the limits are checked. The tests run on threads with a small stack, as the app's own tasks do.
@Suite struct HarmfulFileTests {
  private static func repeated(_ text: String, _ count: Int) -> String {
    String(repeating: text, count: count)
  }

  /// As many as the largest file can hold.
  private static func filled(_ text: String, from start: String = "", to end: String = "") -> String {
    start + repeated(text, (256 * 1_024 - start.utf8.count - end.utf8.count) / text.utf8.count) + end
  }

  private static let marks = repeated("\u{301}\u{316}", 60_000)
  private static let twoBlocks = repeated("\u{301}", 60_000) + repeated("\u{316}", 60_000)

  private static let longKeys: [String] = [
    "? \(marks)\n: 1", "? \(twoBlocks)\n: 1", "? \"\(repeated("\\u0301\\U00000316", 16_000))\"\n: 1",
    "? \"\(repeated("\\u0301\\\n \u{316}", 20_000))\"\n: 1", "? \(repeated("\u{F73}\u{F71}", 40_000))\n: 1",
    "\(repeated("a: 1\n", 2))? \(marks)\n: 1",
  ]

  @Test(arguments: longKeys)
  func aLongKeyIsNotCompared(text: String) throws {
    let found = issues(try timed { read(text) })
    #expect(found.last?.code == .tooLarge)
  }

  private static let longTexts: [String] = [
    "a: \(marks)", "a: \"\(twoBlocks)\"", "# \(marks)\na: 1", "- \(marks)\n- \(marks.dropLast(40_000))",
  ]

  @Test(arguments: longTexts)
  func aLongTextWithMarksIsHandedOver(text: String) throws {
    _ = try timed { try tree(read(text)) }
  }

  private static let longNames: [(String, ConfigIssueCode)] = [
    ("a: &\(marks) 1", ConfigIssueCode.syntax), ("a: *\(marks)", .syntax), ("a: !\(marks) 1", .syntax),
    ("\(marks): 1", .syntax), ("{\(marks)}", .tooLarge),
  ]

  @Test(arguments: longNames)
  func aLongNameWithMarksIsRefused(text: String, code: ConfigIssueCode) throws {
    #expect(try refusal(of: text) == code)
  }

  /// Every field takes such a text without comparing it.
  @Test func aLongTextWithMarksIsRefusedByTheRules() throws {
    let text = """
      version: 1
      clients:
        - id: MARKS
          name: MARKS
          currency: MARKS
          roundingMode: MARKS
          archived: MARKS
          folders:
            - MARKS
      """
    let marks = Self.repeated("\u{301}\u{316}", 9_000)
    let found = try timed { allIssues(read(text.replacingOccurrences(of: "MARKS", with: marks))) }
    #expect(!found.isEmpty)
  }

  /// The longest keys, with the marks in the order that takes longest.
  @Test func manyKeysWithMarksAreFast() throws {
    let keys = (0..<250).map { "? \(Self.repeated("\u{301}\u{316}", 250))\(Self.repeated("x", $0 % 20))\($0)\n: 1\n" }
    _ = try timed { try tree(read(keys.joined())) }
    #expect(try refusal(of: Self.repeated(keys[0], 250)) == .duplicateKey)
  }

  @Test func aliasesAreNotReplaced() throws {
    let memory = MemoryUse()
    let found = issues(try timed { try readFixture("traps/growing-aliases.yaml") })
    #expect(Set(found.map(\.code)) == [.aliasNotAllowed])
    #expect(try memory.growth() < 200_000_000)
  }

  private static let aliasKeys: [String] = [
    "*a9 : 1", "? *a9\n: 1", "? [*a9]\n: 1", "? {b: *a9}\n: 1", "b: {*a9 : 1}", "b: [? *a9 : 1]", "b: [*a9:1]",
    "b: {*a9:1}", "b: [*a9:1, *a9:1]",
  ]

  @Test(arguments: aliasKeys)
  func aliasesInKeysAreNotReplaced(key: String) throws {
    let lines = try String(contentsOf: Fixtures.url("config/traps/growing-aliases.yaml"), encoding: .utf8)
    #expect(try refusal(of: lines + key) == .aliasNotAllowed)
  }

  private static let listKeys: [(String, String)] = [
    (repeated("- ", 26) + "x", repeated("- ", 26) + "x\n  - z"),
    (repeated("? - - - ", 26) + "x", repeated("? - - - ", 26) + "y"),
    (repeated("[", 26) + "x" + repeated("]", 26), repeated("[", 26) + "x" + repeated("]", 25) + ", z]"),
  ]

  /// Two keys, each twice. To put them in order takes twice as long with every level.
  @Test(arguments: listKeys)
  func aListAsAKeyIsNotCompared(first: String, second: String) throws {
    let text = [first, first, second, second].map { "? \($0)\n: 1\n" }.joined()
    #expect(try refusal(of: text) == .syntax)
  }

  private static let keysInKeys: [String] = [
    "? " + repeated("- ", 990) + "a", repeated("? ", 990) + "a", repeated("? - ", 490) + "a",
    repeated("{", 990) + "a" + repeated("}", 990), repeated("[", 990) + "a" + repeated("]: 1]", 990),
    "[*a:!x |, " + repeated("{", 900) + "x" + repeated("}", 900) + "]",
    (0..<300).map { repeated(" ", 2 * $0) + "?\n" }.joined(),
  ]

  @Test(arguments: keysInKeys)
  func keysInsideKeysAreRefusedAtTheFirst(text: String) throws {
    #expect(try [.syntax, .tooDeep].contains(refusal(of: text)))
  }

  private static let openings: [String] = [
    "[", "[*a:!x |, ", "[*a:!x >, ", "[']', ", "[a\n\"b, ", "[a?, ", "[-, ", "{a: ", "{\"]}\": ", "{\"a\\\\\": ",
    "{a #]}\n: ", "{\n\u{FEFF}a: ", "{x: \"\n---x]\", y: ", "{a: *b, c: ", "- [", "{a: [",
  ]

  private static let beginnings: [String] = [
    "", "a: 1\nb: ", "a: b\n  \"c\nd: ", "a: |\n  \"\nb: ", "a: >-2\n\n  '\nb: ", "a: b'\nb: ", "- \"a\n\"\n- ",
    "--- ", "a: b # \"\nc: ", "%YAML 1.1\n--- ", "# \"\r", "&a ", "!a\n", "---\n\u{FEFF}",
  ]

  /// What opens a level, after what could be taken for a text that goes on.
  @Test(arguments: openings, beginnings)
  func levelsAreRefusedAtTheNinth(piece: String, beginning: String) throws {
    let found = issues(try timed { read(beginning + Self.repeated(piece, 900)) })
    #expect(found.contains { $0.code == .tooDeep || $0.code == .syntax })
    #expect(found.allSatisfy { $0.path.split(separator: "/").count <= 8 })
  }

  @Test func aTagPrefixIsNotCopiedToEveryValue() throws {
    let memory = MemoryUse()
    let text = "%TAG !a! \(Self.repeated("b", 100_000))\n---\n" + Self.repeated("- !a!b\n", 20_000)
    #expect(try refusal(of: text) == .tagNotAllowed)
    #expect(try memory.growth() < 200_000_000)
  }

  @Test(arguments: ["\n", "\r", "\r\n"], ["", "# a\n%YAML 1.1\n", "a: 1\n...\n"])
  func manyTagNamesAreFast(lineEnd: String, beginning: String) throws {
    let names = (0..<17_000).map { "%TAG !\(String($0, radix: 36))! b\(lineEnd)" }.joined()
    let start = beginning.replacingOccurrences(of: "\n", with: lineEnd)
    let clock = ThreadClock()
    let found = issues(read("\(start)\(names)---\(lineEnd)a: 1"))
    #expect(clock.seconds < 0.25)
    #expect(found.map(\.code) == [.tagNotAllowed])
    #expect(found.map(\.mark) == [mark(beginning.split(separator: "\n").count + 1, 1)])
  }

  @Test func aTextMayHoldWhatLooksLikeATagName() throws {
    _ = try tree(read(Self.repeated("- \"%TAG !a! b\"\n- |\n  %TAG !a! b\n", 5_000)))
  }

  private static let largeFiles: [String] = [
    filled("a: 1\n"), filled("- &a x\n"), filled("- *a\n"), filled("- !x\n"), filled("- ["), filled("["), filled("{"),
    filled("- "), filled("? "), filled("[\n"), filled("a,", from: repeated("[", 8)),
    filled("a,", from: repeated("[", 990)), filled("{a},", from: "[", to: "]"), filled("- [a, b]\n"), filled(":\n"),
    filled("\n"), filled("#\n", to: "a: 1"), filled("%FOO a\n"), filled(" \n", from: "a: \"", to: "\""),
    filled("\\"), filled("\\\\", from: "a: \"", to: "\""), filled("  b\n", from: "a: |\n"),
    filled("b\n  ", from: "a: "),
    (0..<19_000).map { "k\($0): 1\n" }.joined(), (0..<700).map { repeated(" ", $0) + "-\n" }.joined(),
  ]

  @Test(arguments: largeFiles)
  func aFileOfTheLargestSizeIsFast(text: String) throws {
    _ = try refusal(of: text)
  }

  /// In a process of its own, where nothing else takes memory. What a file leaves shows in every round, and what the
  /// system keeps for later does not.
  @Test func nothingOfARefusedFileStaysInMemory() async {
    await #expect(processExitsWith: .success) {
      let texts = [
        "a: b\nc: [d, 'e', &f g]\nh: *f\n", "a: 1\n---\nb: 2\n", "a: \"b\nc: 1", "a: !x 1\n? [b]\n: 1", "a: \u{7}",
        "[[[[[[[[[1]]]]]]]]]", "%TAG !a! b\n---\na: 1", "? \(String(repeating: "k", count: 2_000))\n: 1", "a: 1\na: 2",
        "", "a: 1",
      ].map { Data($0.utf8) }
      func blocks() -> Int {
        var use = malloc_statistics_t()
        malloc_zone_statistics(nil, &use)
        return Int(use.blocks_in_use)
      }
      let rounds = (0..<6).map { _ in
        let before = blocks()
        for _ in 0..<500 { for text in texts { autoreleasepool { _ = YAMLConfigCodec.read(text) } } }
        return blocks() - before
      }
      exit(rounds.contains { $0 < 250 } ? 0 : 1)
    }
  }

  private func refusal(of text: String) throws -> ConfigIssueCode? {
    issues(try timed { read(text) }).first?.code
  }

  private func timed<Result>(_ work: () throws -> Result) throws -> Result {
    let clock = ThreadClock()
    let result = try work()
    #expect(clock.seconds < 1)
    return result
  }
}
