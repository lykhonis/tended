import Testing
import TrackerCore

@Suite struct IdentifiersTests {
  private let website = ConfigProject(id: "website", name: "Website", archived: false)
  private var inForce: ConfigDocument {
    document([client("client-a", projects: [website]), client("client-b")])
  }

  @Test func aClientInForceThatIsMissingIsAnIssue() throws {
    let tree = try SampleYAML.tree(
      """
      version: 1
      clients:
        - id: client-a
          name: A
          projects:
            - id: website
              name: Website
      """)
    let issues = readIssues(tree, current: inForce)
    #expect(issues.map(\.code) == [.removedID])
    #expect(issues.map(\.path) == ["/clients/client-b"])
    #expect(issues.map(\.mark) == [SourceMark(line: 3, column: 3)])
  }

  @Test func aProjectInForceThatIsMissingIsAnIssue() throws {
    let tree = try SampleYAML.tree(
      """
      version: 1
      clients:
        - id: client-b
          name: B
        - id: client-a
          name: A
          projects:
            - id: app
              name: App
      """)
    let issues = readIssues(tree, current: inForce)
    #expect(issues.map(\.code) == [.removedID])
    #expect(issues.map(\.path) == ["/clients/client-a/projects/website"])
    #expect(issues.map(\.mark) == [SourceMark(line: 8, column: 7)])
  }

  @Test func withoutAListTheIssueIsAtTheMapThatLacksIt() throws {
    let noClients = readIssues(try SampleYAML.tree("\nversion: 1"), current: inForce)
    #expect(noClients.map(\.path) == ["/clients/client-a", "/clients/client-b"])
    #expect(noClients.map(\.mark) == [SourceMark(line: 2, column: 1), SourceMark(line: 2, column: 1)])
    let noProjects = readIssues(
      try SampleYAML.tree("version: 1\nclients:\n  - id: client-b\n    name: B\n  - id: client-a\n    name: A"),
      current: inForce)
    #expect(noProjects.map(\.path) == ["/clients/client-a/projects/website"])
    #expect(noProjects.map(\.mark) == [SourceMark(line: 5, column: 5)])
  }

  @Test func aChangedIdentifierIsARemovedOne() {
    let renamed = document([client("client-a", projects: [website]), client("client-c")])
    #expect(Config.validate(renamed, current: inForce).map(\.code) == [.removedID])
  }

  @Test func anArchivedClientAndARenamedOneAreNoIssue() {
    let changed = document([client("client-b", archived: true), client("client-a", name: "New", projects: [website])])
    #expect(Config.validate(changed, current: inForce) == [])
  }

  @Test func afterAnUndoTheClientItAddedMayBeMissing() throws {
    let before = document([client("client-a")])
    let after = document([client("client-a"), client("client-b")])
    func history(isUndone: Bool) -> ConfigHistory {
      ConfigHistory(versions: [
        version(1, before, from: "2026-01-01"), version(2, after, from: "2026-01-02", undone: isUndone),
      ])
    }
    let tree = Config.write(before)
    #expect(readIssues(tree, current: history(isUndone: false).current).map(\.code) == [.removedID])
    #expect(try readDocument(tree, current: history(isUndone: true).current) == before)
  }
}
