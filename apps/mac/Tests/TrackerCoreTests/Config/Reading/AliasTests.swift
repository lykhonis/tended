import Testing
import TrackerCore

@Suite struct AliasTests {
  private let version = ConfigTreeEntry(
    key: "version", keyMark: SourceMark(line: 1, column: 1),
    value: .scalar("1", quoted: false, SourceMark(line: 1, column: 10)))

  @Test func aScalarAtTwoPlacesIsAnAlias() throws {
    let folder = ConfigTree.scalar("/work", quoted: false, SourceMark(line: 3, column: 5))
    let other = ConfigTree.scalar("/play", quoted: false, SourceMark(line: 4, column: 5))
    let tree = file(["ignoredFolders": .list([folder, other, folder], SourceMark(line: 3, column: 3))])
    #expect(places(tree) == [Place(code: .aliasNotAllowed, line: 3, column: 5, path: "/ignoredFolders/2")])
  }

  @Test func anAliasOfAMapIsOneIssueAndNothingElseIsReported() throws {
    let client = try SampleYAML.tree("\n\n  id: client-a\n  name: Client A\n  rate: 1")
    let tree = file(["clients": .list([client, client], SourceMark(line: 3, column: 1))])
    #expect(places(tree) == [Place(code: .aliasNotAllowed, line: 3, column: 3, path: "/clients/1")])
  }

  @Test(arguments: [[], [ConfigTree.scalar("/work", quoted: false, SourceMark(line: 3, column: 7))]])
  func anAliasOfAListIsOneIssue(items: [ConfigTree]) {
    let list = ConfigTree.list(items, SourceMark(line: 3, column: 5))
    let tree = file(["clients": list, "ignoredFolders": list])
    #expect(places(tree) == [Place(code: .aliasNotAllowed, line: 3, column: 5, path: "/ignoredFolders")])
  }

  @Test func eachFurtherUseIsAnIssue() {
    let folder = ConfigTree.scalar("/work", quoted: false, SourceMark(line: 3, column: 5))
    let tree = file(["ignoredFolders": .list([folder, folder, folder], SourceMark(line: 3, column: 3))])
    #expect(places(tree).map(\.path) == ["/ignoredFolders/1", "/ignoredFolders/2"])
  }

  @Test func anAliasOfAKeyIsAnAlias() {
    let tree = ConfigTree.map(
      [
        version,
        ConfigTreeEntry(
          key: "settings", keyMark: SourceMark(line: 2, column: 1),
          value: .scalar("version", quoted: false, SourceMark(line: 1, column: 1))),
      ], SourceMark(line: 1, column: 1))
    #expect(places(tree) == [Place(code: .aliasNotAllowed, line: 1, column: 1, path: "/settings")])
  }

  @Test func anAliasUsedAsAKeyIsAnAlias() {
    let place = SourceMark(line: 2, column: 11)
    let tree = ConfigTree.map(
      [
        version,
        ConfigTreeEntry(
          key: "settings", keyMark: SourceMark(line: 2, column: 1), value: .scalar("clients", quoted: false, place)),
        ConfigTreeEntry(key: "clients", keyMark: place, value: .list([], SourceMark(line: 3, column: 5))),
      ], SourceMark(line: 1, column: 1))
    #expect(places(tree) == [Place(code: .aliasNotAllowed, line: 2, column: 11, path: "/clients")])
  }

  @Test func valuesWithoutAPlaceAreNoAliases() throws {
    let tree = Config.write(document(ignoredFolders: ["/work", "/play"]))
    #expect(try readDocument(tree).ignoredFolders == ["/work", "/play"])
  }

  private struct Place: Equatable {
    let code: ConfigIssueCode
    let line: Int?
    let column: Int?
    let path: String
  }

  private func places(_ tree: ConfigTree) -> [Place] {
    readIssues(tree).map { Place(code: $0.code, line: $0.mark?.line, column: $0.mark?.column, path: $0.path) }
  }

  private func file(_ values: KeyValuePairs<String, ConfigTree>) -> ConfigTree {
    let entries = values.enumerated().map { index, value in
      ConfigTreeEntry(key: value.key, keyMark: SourceMark(line: 100 + index, column: 1), value: value.value)
    }
    return .map([version] + entries, SourceMark(line: 1, column: 1))
  }
}
