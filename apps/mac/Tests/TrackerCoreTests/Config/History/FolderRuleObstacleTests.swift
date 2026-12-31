import Testing

@testable import TrackerCore

@Suite struct FolderRuleObstacleTests {
  private static let day: LocalDay = "2026-01-15"
  private static let folder = "/play/tools"

  private func document(
    _ folders: [String] = [], archived: Bool = false, projects: [ConfigProject] = [], ignored: [String] = [],
    shared: [String] = []
  ) -> ConfigDocument {
    let client = { (id: String, folders: [String], projects: [ConfigProject], archived: Bool) in
      ConfigClient(
        id: id, name: id, archived: archived, terms: .defaults, projects: projects,
        folders: folders.map { ConfigFolder(path: $0, projectID: nil) }, sites: [], apps: [])
    }
    return Config.empty.replacing(
      clients: [client("client-a", folders, [], false), client("client-b", [], projects, archived)],
      ignoredFolders: ignored, sharedFolders: shared.map { ConfigSharedFolder(path: $0) })
  }

  private func obstacle(
    _ document: ConfigDocument, folder: String = folder, to clientID: String = "client-b", projectID: String? = nil
  ) -> FolderRuleObstacle? {
    ConfigHistory(versions: []).adding(document, appliesFrom: "2026-01-01")
      .obstacle(toRuleFor: folder, clientID: clientID, projectID: projectID, on: Self.day)
  }

  @Test func aFolderWithoutARuleAndOneBelowTheRuleOfAnotherClientHaveNone() {
    #expect(obstacle(document()) == nil)
    #expect(obstacle(document(["/play"])) == nil)
    #expect(obstacle(document(["/play/tool"])) == nil)
  }

  @Test(arguments: ["/play", "/play/tools", "/PLAY/Tools"]) func aSharedOrIgnoredFolderHasOne(path: String) {
    #expect(obstacle(document(shared: [path])) == .shared)
    #expect(obstacle(document(ignored: [path])) == .ignored)
  }

  @Test(arguments: ["/play/tools", "/Play/TOOLS"]) func aFolderThatHasARuleItselfHasOne(path: String) {
    #expect(obstacle(document([path])) == .hasRule)
    #expect(obstacle(document([path]), to: "client-a") == .hasRule)
  }

  @Test func aRuleThatWouldDecideTheSameHasOne() {
    #expect(obstacle(document(["/play"]), to: "client-a") == .decidesTheSame)
  }

  @Test func aClientOrProjectThatIsArchivedOrGoneHasOne() {
    let projects = [("website", false), ("retired", true)].map { ConfigProject(id: $0, name: $0, archived: $1) }
    #expect(obstacle(document(projects: projects), projectID: "website") == nil)
    #expect(obstacle(document(projects: projects), projectID: "retired") == .noSuchTarget)
    #expect(obstacle(document(projects: projects), projectID: "gone") == .noSuchTarget)
    #expect(obstacle(document(archived: true)) == .noSuchTarget)
    #expect(obstacle(document(), to: "gone") == .noSuchTarget)
  }

  @Test func theDocumentInForceCountsAlsoWhenItAppliesLater() {
    let history = ConfigHistory(versions: []).adding(document(), appliesFrom: "2026-01-01")
      .adding(document(shared: ["/play"]), appliesFrom: "2026-02-01")
    #expect(history.rule(folder: Self.folder, on: Self.day) == nil)
    #expect(history.obstacle(toRuleFor: Self.folder, clientID: "client-b", projectID: nil, on: Self.day) == .shared)
  }

  @Test func theRuleOfTheDayCountsAlsoWhenTheDocumentInForceHasNone() {
    let history = ConfigHistory(versions: []).adding(document(shared: ["/play"]), appliesFrom: "2026-01-01")
      .adding(document(), appliesFrom: "2026-02-01")
    #expect(history.obstacle(toRuleFor: Self.folder, clientID: "client-b", projectID: nil, on: Self.day) == .shared)
  }
}
