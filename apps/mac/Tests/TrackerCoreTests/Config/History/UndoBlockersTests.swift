import Testing
import TrackerCore

@Suite struct UndoBlockersTests {
  private let website = ConfigProject(id: "website", name: "Website", archived: false)
  private let app = ConfigProject(id: "app", name: "App", archived: false)

  private var history: ConfigHistory { history(isUndone: false) }

  private func history(isUndone: Bool) -> ConfigHistory {
    ConfigHistory(versions: [
      version(1, document([client("client-a", projects: [website])]), from: "2026-01-01"),
      version(
        2, document([client("client-a", projects: [website, app]), client("client-b", projects: [website])]),
        from: "2026-01-05", undone: isUndone),
    ])
  }

  private func blockers(
    _ version: Int, clientIDs: Set<String> = [], projectIDs: [String: Set<String>] = [:]
  ) -> [String] {
    Config.undoBlockers(
      history: history, version: version, references: ConfigReferences(clientIDs: clientIDs, projectIDs: projectIDs))
  }

  @Test func nothingNamedBlocksNothing() {
    #expect(blockers(2).isEmpty)
    #expect(blockers(2, clientIDs: ["client-a", "client-z"], projectIDs: ["client-a": ["website"]]).isEmpty)
  }

  @Test func aNamedClientBlocks() {
    #expect(blockers(2, clientIDs: ["client-a", "client-b"]) == ["client-b"])
  }

  @Test func aNamedProjectBlocksWithItsClient() {
    #expect(blockers(2, clientIDs: ["client-a"], projectIDs: ["client-a": ["app"]]) == ["client-a/app"])
    #expect(
      blockers(2, clientIDs: ["client-b"], projectIDs: ["client-b": ["website"]]) == ["client-b", "client-b/website"])
  }

  @Test func onlyWhatTheUndoTakesAwayBlocks() {
    #expect(blockers(1, clientIDs: ["client-a"]) == ["client-a"])
    #expect(blockers(9, clientIDs: ["client-a", "client-b"]).isEmpty)
    let undone = history(isUndone: true)
    let references = ConfigReferences(clientIDs: ["client-a", "client-b"], projectIDs: [:])
    #expect(Config.undoBlockers(history: undone, version: 2, references: references).isEmpty)
    #expect(Config.undoBlockers(history: undone, version: 1, references: references) == ["client-a"])
  }

  private func historyWithComments(undone: Set<Int> = []) -> ConfigHistory {
    let one = document([client("client-a")])
    let two = document([client("client-a"), client("client-b")])
    return ConfigHistory(versions: [
      version(4, one, from: "2026-01-04", undone: undone.contains(4)),
      version(5, two, from: "2026-01-05", undone: undone.contains(5)),
      version(6, two, from: "2026-01-06", undone: undone.contains(6)),
      version(7, two, from: "2026-01-07", undone: undone.contains(7)),
    ])
  }

  @Test func aClientOfTheChangeBlocksBelowEditsOfComments() {
    let references = ConfigReferences(clientIDs: ["client-a", "client-b"], projectIDs: [:])
    let history = historyWithComments(undone: [7])
    #expect(Config.undoBlockers(history: history, version: 5, references: references) == ["client-b"])
    #expect(Config.undoBlockers(history: history, version: 6, references: references).isEmpty)
  }
}
