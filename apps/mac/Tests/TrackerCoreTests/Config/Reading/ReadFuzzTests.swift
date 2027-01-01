import Testing
import TrackerCore
import TrackerTestSupport

/// Makes trees of any shape, and valid trees with a few places changed.
private struct RandomTrees {
  var generator: SeededGenerator

  private static let keys = [
    "version", "settings", "clients", "ignoredFolders", "id", "name", "archived", "rate", "currency", "agentRate",
    "agentBilled", "projects", "folders", "path", "project", "idleAfterSeconds", "roundingMode", "<<", "", "é~/",
    "sites", "apps", "host", "port", "bundle", "ignoredSites", "ignoredApps", "capture", "windows", "chromeTabs",
    "excludedApps", "excludedSites",
  ]
  private static let texts = [
    "1", "2", "", "no", "true", "client-a", "client-b", "website", "/", "/work", "/work/../a", "100.1234", "1e400",
    "NaN",
    "-1", "EUR", "ABC", "\u{212A}RW", "none", "99999999999999999999", "9999999999999999999999999999999999999999", "\n",
    "\0",
    "\u{301}", "/\u{301}", "👩‍💻", "a\u{202E}b", String(repeating: "\u{301}\u{316}", count: 40), "/a\u{7}",
    "code.example", "Code.example", "443", "0", "65536", "/client-a", "/client-a/", "com.example.chat",
    "com.example.Chat",
  ]

  mutating func integer(_ range: ClosedRange<Int>) -> Int {
    Int.random(in: range, using: &generator)
  }

  mutating func mark() -> SourceMark? {
    integer(0...3) == 0 ? nil : SourceMark(line: integer(1...400), column: integer(1...80))
  }

  mutating func tree(depth: Int) -> ConfigTree {
    switch integer(0...(depth == 0 ? 1 : 3)) {
    case 2: .list((0..<integer(0...4)).map { _ in tree(depth: depth - 1) }, mark())
    case 3: .map((0..<integer(0...6)).map { _ in entry(depth: depth - 1) }, mark())
    default: .scalar(Self.texts.randomElement(using: &generator) ?? "", quoted: integer(0...1) == 0, mark())
    }
  }

  mutating func entry(depth: Int) -> ConfigTreeEntry {
    ConfigTreeEntry(
      key: Self.keys.randomElement(using: &generator) ?? "", keyMark: mark(), value: tree(depth: depth))
  }

  mutating func changed(_ tree: ConfigTree) -> ConfigTree {
    if integer(0...40) == 0 { return self.tree(depth: 3) }
    switch tree {
    case .scalar:
      return tree
    case .list(let items, let mark):
      return .list(items.map { changed($0) }, mark)
    case .map(let entries, let mark):
      var changed = entries.map { ConfigTreeEntry(key: $0.key, keyMark: $0.keyMark, value: self.changed($0.value)) }
      if integer(0...20) == 0 { changed.append(entry(depth: 2)) }
      if integer(0...20) == 0, !changed.isEmpty { changed.remove(at: integer(0...(changed.count - 1))) }
      return .map(changed, mark)
    }
  }
}

@Suite struct ReadFuzzTests {
  @Test(arguments: 0..<2000 as Range<UInt64>)
  func aTreeOfAnyShapeGivesAResult(seed: UInt64) throws {
    var random = RandomTrees(generator: SeededGenerator(seed: seed))
    try expectAResult(random.tree(depth: 6))
  }

  @Test(arguments: 0..<2000 as Range<UInt64>)
  func aChangedFileGivesAResult(seed: UInt64) throws {
    var configs = RandomConfigs(generator: SeededGenerator(seed: seed))
    var random = RandomTrees(generator: SeededGenerator(seed: seed))
    try expectAResult(random.changed(Config.write(configs.document())))
  }

  /// A document that passes can be stored, written and read again.
  private func expectAResult(_ tree: ConfigTree) throws {
    switch Config.read(tree, current: Config.empty) {
    case .issues(let issues):
      #expect(!issues.isEmpty)
    case .document(let document):
      #expect(Config.validate(document, current: document) == [])
      #expect(try readDocument(Config.write(document)) == document)
      #expect(try Config.decode(Config.encode(document)) == document)
    }
  }
}
