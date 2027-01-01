import Foundation
import Testing
import TrackerConfig
import TrackerCore
import TrackerTestSupport
import Yams

/// Any bytes give a result within a second. A tree is the one that Yams composes from the same text.
@Suite struct ReadFuzzTests {
  private static let pieces = [
    "a", "b", ":", ": ", "- ", "? ", "[", "]", "{", "}", ",", "\"", "'", "#", " #", "\n", "\n  ", "\n    ", "\r\n",
    "\t",
    " ", "&a ", "*a", "*a:", "!x ", "!", "!!str ", "|", ">", "|\n", ">-\n", "---\n", "...\n", "%YAML 1.1\n", "\\",
    "\\u0301", "\u{301}",
    "ü", "\u{FEFF}", "\u{85}", "\u{2028}", "\u{7}", "<<", "~", "1e3",
  ]

  @Test(arguments: 0..<2000 as Range<UInt64>)
  func randomBytesGiveAResult(seed: UInt64) {
    var generator = SeededGenerator(seed: seed)
    let count = Int.random(in: 0...300, using: &generator)
    expectAResult(Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
  }

  @Test(arguments: 0..<20_000 as Range<UInt64>)
  func randomPiecesOfYAMLGiveAResult(seed: UInt64) {
    var generator = SeededGenerator(seed: seed)
    let count = Int.random(in: 1...24, using: &generator)
    let text = (0..<count).map { _ in Self.pieces.randomElement(using: &generator) ?? "" }.joined()
    expectAResult(Data(text.utf8))
  }

  @Test(arguments: 0..<4000 as Range<UInt64>)
  func theExampleWithChangesGivesAResult(seed: UInt64) throws {
    var generator = SeededGenerator(seed: seed)
    var data = try Data(contentsOf: Fixtures.url("config/valid.yaml"))
    for _ in 0..<Int.random(in: 1...6, using: &generator) {
      let start = Int.random(in: 0...data.count, using: &generator)
      let end = min(data.count, start + Int.random(in: 0...4, using: &generator))
      let isByte = Bool.random(using: &generator)
      let piece = Self.pieces.randomElement(using: &generator) ?? ""
      data.replaceSubrange(
        start..<end, with: isByte ? [UInt8.random(in: .min ... .max, using: &generator)] : Array(piece.utf8))
    }
    expectAResult(data)
  }

  /// Short pieces repeated often, in which nesting can hide.
  @Test(arguments: 0..<1500 as Range<UInt64>)
  func repeatedPiecesGiveAResult(seed: UInt64) {
    var generator = SeededGenerator(seed: seed)
    func text(_ count: ClosedRange<Int>) -> String {
      (0..<Int.random(in: count, using: &generator)).map { _ in Self.pieces.randomElement(using: &generator) ?? "" }
        .joined()
    }
    let text = text(0...4) + String(repeating: text(1...5), count: 900)
    let clock = ThreadClock()
    _ = YAMLConfigCodec.read(Data(text.utf8))
    #expect(clock.seconds < 1)
  }

  @Test func theFixturesGiveTheTreeOfYams() throws {
    for name in [
      "valid", "every-key", "traps/client-named-no", "traps/id-1e3", "traps/merge-key", "traps/quoted-number",
    ] {
      expectAResult(try Data(contentsOf: Fixtures.url("config/\(name).yaml")))
    }
  }

  @Test(arguments: 0..<1000 as Range<UInt64>)
  func aRandomDocumentGivesTheTreeOfYams(seed: UInt64) {
    var random = RandomDocuments(generator: SeededGenerator(seed: seed))
    expectAResult(Data(YAMLConfigCodec.write(Config.write(random.document()), firstLine: "#").utf8))
  }

  private func expectAResult(_ data: Data) {
    let clock = ThreadClock()
    let result = YAMLConfigCodec.read(data)
    #expect(clock.seconds < 1)
    let text = String(data: data, encoding: .utf8)
    // Without rules Yams takes no text for a number or a boolean.
    let node = text.flatMap { try? Yams.compose(yaml: $0, .basic, .default, .utf8) }
    switch result {
    case .issues(let issues):
      #expect(!issues.isEmpty)
      #expect(issues.allSatisfy { $0.mark != nil })
      let onlyOurs = issues.contains { $0.code != .syntax || $0.detail.hasPrefix("A key") || $0.detail.contains("U+") }
      #expect(node == nil || onlyOurs, "\(text ?? "")")
    case .tree(let tree):
      #expect(node.map { ConfigTree($0) } == tree, "\(text ?? "")")
    }
  }
}

extension ConfigTree {
  fileprivate init(_ node: Node) {
    let mark = node.mark.map { SourceMark(line: $0.line, column: $0.column) }
    switch node {
    case .scalar(let scalar):
      self = .scalar(scalar.string, quoted: scalar.style != .plain, mark)
    case .sequence(let list):
      self = .list(list.map { ConfigTree($0) }, mark)
    case .mapping(let map):
      self = .map(
        map.map {
          ConfigTreeEntry(
            key: $0.key.scalar?.string ?? "", keyMark: ConfigTree($0.key).mark, value: ConfigTree($0.value))
        }, mark)
    case .alias:
      self = .scalar("", quoted: false, nil)
    }
  }

  private var mark: SourceMark? {
    switch self {
    case .map(_, let mark), .list(_, let mark), .scalar(_, _, let mark): mark
    }
  }
}
