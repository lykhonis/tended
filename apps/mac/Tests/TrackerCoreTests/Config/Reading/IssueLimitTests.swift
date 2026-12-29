import Testing
import TrackerCore

/// A small file can hold many errors, each below long names. What is reported stays small.
@Suite struct IssueLimitTests {
  @Test func manyAliasesBelowALongKeyGiveASmallResult() {
    let alias = ConfigTree.scalar("a", quoted: false, SourceMark(line: 2, column: 3))
    let list = ConfigTree.list(Array(repeating: alias, count: 19_001), SourceMark(line: 2, column: 1))
    let tree = ConfigTree.map([entry(String(repeating: "k", count: 100_000), 1, list)], SourceMark(line: 1, column: 1))
    let issues = readIssues(tree)
    #expect(issues.count == 100)
    #expect(size(issues) < 50_000)
    #expect(issues.last?.detail.hasSuffix(" 18900 more errors are not listed.") == true)
  }

  @Test func manyUnknownKeysBelowALongPathGiveASmallResult() {
    let path = ConfigTree.scalar("/" + String(repeating: "a", count: 1_023), quoted: true, nil)
    let unknown = (0..<19_000).map { entry("k\($0)", 10 + $0, .scalar("", quoted: false, nil)) }
    let issues = readIssues(file(folder: [entry("path", 9, path)] + unknown))
    #expect(issues.count == 100)
    #expect(size(issues) < 100_000)
    #expect(issues.map(\.mark?.line) == (10..<110).map { $0 })
    #expect(issues.last?.detail.hasSuffix(" 18900 more errors are not listed.") == true)
    #expect(issues.dropLast().allSatisfy { !$0.detail.contains("more errors") })
  }

  @Test func aHundredIssuesAreAllListed() {
    let unknown = (0..<100).map { entry("k\($0)", 10 + $0, .scalar("", quoted: false, nil)) }
    let issues = readIssues(file(folder: [entry("path", 9, .scalar("/a", quoted: true, nil))] + unknown))
    #expect(issues.count == 100)
    #expect(issues.allSatisfy { !$0.detail.contains("more errors") })
  }

  @Test func aDocumentGivesNoMoreThanAFile() {
    let clients = (0..<300).map { number in
      client("client-\(number)", terms(amount(1, "EUR"), agentRate: amount(1, "USD"), roundingStepMinutes: 0))
    }
    let issues = Config.validate(document(clients), current: Config.empty)
    #expect(issues.count == 100)
    #expect(issues.last?.detail.hasSuffix(" 500 more errors are not listed.") == true)
  }

  @Test func eachPartOfAPathIsCutAtItsLength() {
    let long = String(repeating: "e\u{301}", count: 150)
    let tree = ConfigTree.map(
      [entry("version", 1, .scalar("1", quoted: false, nil)), entry(long, 2, .scalar("", quoted: false, nil))], nil)
    #expect(readIssues(tree).map(\.path) == ["/" + String(repeating: "e\u{301}", count: 100) + "…"])
    let exact = String(repeating: "k", count: 200)
    let other = ConfigTree.map(
      [entry("version", 1, .scalar("1", quoted: false, nil)), entry(exact, 2, .scalar("", quoted: false, nil))], nil)
    #expect(readIssues(other).map(\.path) == ["/" + exact])
  }

  private func entry(_ key: String, _ line: Int, _ value: ConfigTree) -> ConfigTreeEntry {
    ConfigTreeEntry(key: key, keyMark: SourceMark(line: line, column: 1), value: value)
  }

  private func file(folder: [ConfigTreeEntry]) -> ConfigTree {
    let client = ConfigTree.map(
      [
        entry("id", 3, .scalar("a", quoted: true, nil)), entry("name", 4, .scalar("A", quoted: true, nil)),
        entry("folders", 5, .list([.map(folder, nil)], nil)),
      ], nil)
    return .map(
      [entry("version", 1, .scalar("1", quoted: false, nil)), entry("clients", 2, .list([client], nil))], nil)
  }

  private func size(_ issues: [ConfigIssue]) -> Int {
    issues.reduce(0) { $0 + $1.path.utf8.count + $1.detail.utf8.count }
  }
}
