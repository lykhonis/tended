import Foundation
import Testing
import TrackerConfig
import TrackerCore
import TrackerTestSupport

@Suite struct WriteTests {
  private static let comment = "# yaml-language-server: $schema=./config.schema.json"

  @Test func theExampleIsWrittenInBlockStyle() throws {
    let text = YAMLConfigCodec.write(Config.write(try document(readFixture("valid.yaml"))), firstLine: Self.comment)
    #expect(
      text == """
        # yaml-language-server: $schema=./config.schema.json
        version: 1
        settings:
          idleAfterSeconds: 240
        clients:
        - id: "client-a"
          name: "Client A"
          rate: "100"
          currency: "EUR"
          agentRate: "50"
          roundingMode: "nearest"
          projects:
          - id: "website"
            name: "Website"
          folders:
          - path: "/Users/example/work/client-a"
          - path: "/Users/example/work/client-a/site"
            project: "website"
        - id: "client-b"
          name: "Client B"
          archived: true
        ignoredFolders:
        - "/Users/example/play"
        sharedFolders:
        - path: "/Users/example/work/shared"

        """)
  }

  @Test func theEmptyConfigurationIsTwoLines() {
    #expect(
      YAMLConfigCodec.write(Config.write(Config.empty), firstLine: Self.comment) == "\(Self.comment)\nversion: 1\n")
  }

  @Test func aTextStaysReadableAndOnOneLine() {
    let text = "Ünï 日本 " + String(repeating: "word ", count: 60)
    let tree = ConfigTree.map([entry("name", .scalar(text, quoted: true, nil))], nil)
    #expect(YAMLConfigCodec.write(tree, firstLine: Self.comment) == "\(Self.comment)\nname: \"\(text)\"\n")
  }

  @Test(arguments: [
    "a: b", "a #b", "a \"b\" 'c'", "a\nb", "a\r\nb\n\n", "  a", "a  ", " ", "", "\t", "\\", "\\n", "\0", "\u{7}\u{1B}",
    "\u{85}\u{2028}\u{2029}", "\u{FEFF}a", "👩‍💻", "e\u{301}", "\u{e9}", "\u{E000}*", "%TAG", "---",
    String(repeating: "word ", count: 60), String(repeating: "\u{301}\u{316}", count: 512),
  ])
  func aTextSurvivesWritingAndReading(text: String) throws {
    let tree = ConfigTree.map(
      [
        entry("name", .scalar(text, quoted: true, nil)),
        entry(
          "list",
          .list([.scalar(text, quoted: true, nil), .map([entry("a", .scalar(text, quoted: true, nil))], nil)], nil)),
      ], nil)
    let result = try writtenAndRead(tree)
    #expect(result == tree)
    guard case .map(let entries, _) = result, case .scalar(let read, _, _)? = entries.first?.value else { return }
    #expect(read.unicodeScalars.elementsEqual(text.unicodeScalars))
  }

  @Test(arguments: [
    "", " a", "a: b", "- a", "? a", "#", "\"", "<<", "*a", "&a", "!a", "a\nb", String(repeating: "k", count: 200),
  ])
  func aKeySurvivesWritingAndReading(key: String) throws {
    let tree = ConfigTree.map([entry(key, .scalar("1", quoted: false, nil)), entry("other", .map([], nil))], nil)
    #expect(try writtenAndRead(tree) == tree)
  }

  @Test func emptyCollectionsAndValuesSurvive() throws {
    let tree = ConfigTree.map(
      [entry("a", .list([], nil)), entry("b", .map([], nil)), entry("c", .scalar("", quoted: false, nil))], nil)
    #expect(try writtenAndRead(tree) == tree)
  }

  @Test(arguments: 0..<1000 as Range<UInt64>)
  func aRandomDocumentSurvivesWritingAndReading(seed: UInt64) throws {
    var random = RandomDocuments(generator: SeededGenerator(seed: seed))
    let expected = random.document()
    let tree = Config.write(expected)
    let result = read(YAMLConfigCodec.write(tree, firstLine: Self.comment))
    #expect(try writtenAndRead(tree) == tree)
    #expect(try document(result) == expected)
  }

  private func writtenAndRead(_ tree: ConfigTree) throws -> ConfigTree {
    let result = read(YAMLConfigCodec.write(tree, firstLine: Self.comment))
    return withoutMarks(try TrackerConfigTests.tree(result))
  }

  private func entry(_ key: String, _ value: ConfigTree) -> ConfigTreeEntry {
    ConfigTreeEntry(key: key, keyMark: nil, value: value)
  }

  private func withoutMarks(_ tree: ConfigTree) -> ConfigTree {
    switch tree {
    case .scalar(let text, let quoted, _): .scalar(text, quoted: quoted, nil)
    case .list(let items, _): .list(items.map { withoutMarks($0) }, nil)
    case .map(let entries, _): .map(entries.map { entry($0.key, withoutMarks($0.value)) }, nil)
    }
  }
}
