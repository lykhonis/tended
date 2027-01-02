import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct WindowProposalTests {
  private let day: LocalDay = "2026-03-10"
  private let clientA = Target.client(clientID: "client-a", projectID: nil)
  private let none = WindowRule.none

  private func base() throws -> ConfigDocument {
    try readDocument(
      SampleYAML.tree(
        "version: 1\nclients:\n  - id: client-a\n    name: Client A\n  - id: client-b\n    name: Client B\n"))
  }

  private func address(_ text: String) throws -> WebAddress {
    try #require(WebAddress.stored(from: text))
  }

  private func shown(
    app: String = "com.example.editor", document: String? = nil, kind: DocumentKind? = nil,
    address: WebAddress? = nil
  ) -> ShownWindow {
    ShownWindow(
      app: app, appName: nil, title: nil, document: document, documentKind: kind, address: address, webApp: nil)
  }

  private func decision(_ window: ShownWindow, in document: ConfigDocument) -> WindowDecision {
    ConfigHistory(versions: [version(1, document, from: day)]).decision(window: .shown(window), on: day)
  }

  private func proposal(_ window: ShownWindow, target: Target? = nil, in document: ConfigDocument? = nil) throws
    -> ConfigDocument
  {
    let document = try document ?? base()
    let result = WindowProposal.rule(for: window, decidedBy: none, target: target ?? clientA, in: document)
    return try #require(result)
  }

  @Test func aFolderInFrontGivesTheRuleForThatFolder() throws {
    let terminal = shown(document: "/Users/sample/Work/client-a", kind: .folder)
    let proposed = try proposal(terminal)
    #expect(Config.validate(proposed, current: try base()) == [])
    #expect(decision(terminal, in: proposed).target == clientA)
    for other in ["/Users/sample/Work/client-b", "/Users/sample/Work"] {
      #expect(decision(shown(document: other, kind: .folder), in: proposed).target == .unassigned, "\(other)")
    }
  }

  @Test func aFileGivesTheRuleForTheFolderThatHoldsIt() throws {
    let file = shown(document: "/Users/sample/Work/client-a/notes.txt", kind: .file)
    let proposed = try proposal(file)
    #expect(proposed.clients.first?.folders.map(\.path) == ["/Users/sample/Work/client-a"])
    #expect(decision(file, in: proposed).target == clientA)
  }

  @Test func aDocumentOfUnknownKindGivesTheRuleForThePathItself() throws {
    let unknown = shown(document: "/Users/sample/Work/client-a/notes.txt")
    let proposed = try proposal(unknown)
    #expect(proposed.clients.first?.folders.map(\.path) == ["/Users/sample/Work/client-a/notes.txt"])
    #expect(decision(unknown, in: proposed).target == clientA)
    #expect(decision(shown(document: "/Users/sample/Work/client-a/other.txt"), in: proposed).target == .unassigned)
    #expect(decision(shown(document: "/Users/sample/Work/client-a"), in: proposed).target == .unassigned)
  }

  @Test func theProjectOfTheTargetGoesIntoTheRule() throws {
    let proposed = try proposal(
      shown(document: "/w/a", kind: .folder), target: .client(clientID: "client-a", projectID: "website"))
    #expect(proposed.clients.first?.folders == [ConfigFolder(path: "/w/a", projectID: "website")])
  }

  @Test func anAddressGivesASiteRuleWithTheComparableHostAndThePortItStores() throws {
    let address = WebAddress(scheme: "http", host: "Code.Example.", port: 3000, path: "/client-a/x")
    let window = shown(address: address)
    let proposed = try proposal(window)
    #expect(
      proposed.clients.first?.sites == [
        ConfigSite(site: SitePattern(host: "code.example", port: 3000, path: nil), projectID: nil)
      ])
    #expect(Config.validate(proposed, current: try base()) == [])
    #expect(decision(window, in: proposed).target == clientA)
  }

  @Test func anAddressWithoutAStoredPortGivesNone() throws {
    let window = shown(address: try address("https://code.example/x"))
    let proposed = try proposal(window)
    #expect(proposed.clients.first?.sites.map(\.site) == [SitePattern(host: "code.example", port: nil, path: nil)])
  }

  @Test func anAppAloneGivesAnAppRule() throws {
    let window = shown()
    let proposed = try proposal(window)
    #expect(proposed.clients.first?.apps == [ConfigApp(bundleID: "com.example.editor", projectID: nil)])
    #expect(Config.validate(proposed, current: try base()) == [])
    #expect(decision(window, in: proposed).target == clientA)
  }

  @Test func anAddressWithoutAHostGivesTheAppRule() throws {
    let window = shown(address: WebAddress(scheme: "file", host: nil, port: nil, path: nil))
    #expect(try proposal(window).clients.first?.apps.map(\.bundleID) == ["com.example.editor"])
  }

  @Test func nothingIsProposedForTheTargetUnassigned() throws {
    #expect(WindowProposal.rule(for: shown(), decidedBy: none, target: .unassigned, in: try base()) == nil)
  }

  @Test func nothingIsProposedForAClientThatIsNotInTheDocument() throws {
    let target = Target.client(clientID: "client-z", projectID: nil)
    #expect(WindowProposal.rule(for: shown(), decidedBy: none, target: target, in: try base()) == nil)
  }

  @Test func nothingIsProposedWhenARuleDecidesTheWindowAlready() throws {
    let shared = WindowRule.folder(path: "/work/shared")
    let windows = [
      shown(document: "/work/shared/x", kind: .file),
      shown(address: try address("https://code.example/")),
      shown(),
    ]
    for window in windows {
      #expect(WindowProposal.rule(for: window, decidedBy: shared, target: clientA, in: try base()) == nil)
    }
  }

  @Test func aRuleThatExistsAlreadyGivesADocumentThatIsRefusedAsARepeat() throws {
    let first = try proposal(shown())
    let second = try proposal(shown(), target: .client(clientID: "client-b", projectID: nil), in: first)
    #expect(Config.validate(second, current: first).map(\.code).contains(.duplicateApp))
  }

  @Test func excludingTakesTheSiteOfAWindowWithAHostElseTheApp() throws {
    let site = shown(address: WebAddress(scheme: "https", host: "Bank.Example.", port: nil, path: "/x"))
    let base = try base()
    let excluded = WindowProposal.excluding(site, in: base)
    #expect(excluded.capture.excludedSites == ["bank.example"])
    #expect(excluded.capture.excludedApps == [])
    #expect(WindowProposal.excluding(site, in: excluded) == excluded)
    let app = WindowProposal.excluding(shown(), in: base)
    #expect(app.capture.excludedApps == ["com.example.editor"])
    #expect(WindowProposal.excluding(shown(), in: app) == app)
  }

  @Test func ignoringAFolderASiteOrAnAppGivesTheTargetIgnored() throws {
    let base = try base()
    let windows = [
      shown(document: "/Users/sample/Work/play", kind: .folder),
      shown(address: try address("https://video.example/x")),
      shown(app: "com.example.game"),
    ]
    for window in windows {
      let proposed = try #require(WindowProposal.rule(for: window, decidedBy: none, target: .ignored, in: base))
      #expect(Config.validate(proposed, current: base) == [], "\(window)")
      #expect(decision(window, in: proposed).target == .ignored, "\(window)")
    }
  }

  @Test func ignoringPutsEachKindInItsOwnList() throws {
    let base = try base()
    func proposed(_ window: ShownWindow) throws -> ConfigDocument {
      try #require(WindowProposal.rule(for: window, decidedBy: none, target: .ignored, in: base))
    }
    #expect(try proposed(shown(document: "/w/play", kind: .folder)) == base.replacing(ignoredFolders: ["/w/play"]))
    #expect(
      try proposed(shown(address: try address("https://video.example/x")))
        == base.replacing(ignoredSites: [SitePattern(host: "video.example", port: nil, path: nil)]))
    #expect(try proposed(shown(app: "com.example.game")) == base.replacing(ignoredApps: ["com.example.game"]))
  }

  @Test func aFileDirectlyUnderTheRootGivesNoRule() throws {
    let file = shown(document: "/notes.txt", kind: .file)
    #expect(WindowProposal.rule(for: file, decidedBy: none, target: .ignored, in: try base()) == nil)
    #expect(WindowProposal.rule(for: file, decidedBy: none, target: clientA, in: try base()) == nil)
  }

  @Test func bothDocumentsEqualTheFixtureWithTheOneValueReplaced() throws {
    let fixture = try Config.decode(Data(contentsOf: Fixtures.url("config/stored/every-value.json")))
    let site = shown(address: WebAddress(scheme: "https", host: "news.example", port: nil, path: nil))
    #expect(
      WindowProposal.excluding(site, in: fixture)
        == fixture.replacing(
          capture: fixture.capture.replacing(excludedSites: fixture.capture.excludedSites + ["news.example"])))
    let first = fixture.clients[0]
    let target = Target.client(clientID: first.id, projectID: "website")
    func changed(_ client: ConfigClient) -> ConfigDocument {
      fixture.replacing(clients: [client] + fixture.clients.dropFirst())
    }
    #expect(
      WindowProposal.rule(for: shown(document: "/w/new", kind: .folder), decidedBy: none, target: target, in: fixture)
        == changed(first.replacing(folders: first.folders + [ConfigFolder(path: "/w/new", projectID: "website")])))
    #expect(
      WindowProposal.rule(
        for: shown(address: WebAddress(scheme: "https", host: "news.example", port: 8443, path: "/x")),
        decidedBy: none, target: target, in: fixture)
        == changed(
          first.replacing(
            sites: first.sites + [
              ConfigSite(site: SitePattern(host: "news.example", port: 8443, path: nil), projectID: "website")
            ])))
    #expect(
      WindowProposal.rule(for: shown(app: "com.example.new"), decidedBy: none, target: target, in: fixture)
        == changed(first.replacing(apps: first.apps + [ConfigApp(bundleID: "com.example.new", projectID: "website")])))
  }
}
