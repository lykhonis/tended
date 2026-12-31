import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct ReplacingTests {
  private let documentChanges: [String: (ConfigDocument) -> ConfigDocument] = [
    "settings": { $0.replacing(settings: .defaults) },
    "clients": { $0.replacing(clients: []) },
    "ignoredFolders": { $0.replacing(ignoredFolders: []) },
    "sharedFolders": { $0.replacing(sharedFolders: []) },
    "ignoredSites": { $0.replacing(ignoredSites: []) },
    "ignoredApps": { $0.replacing(ignoredApps: []) },
    "capture": { $0.replacing(capture: .defaults) },
  ]
  private let clientChanges: [String: (ConfigClient) -> ConfigClient] = [
    "name": { $0.replacing(name: "Renamed client") },
    "archived": { $0.replacing(archived: false) },
    "terms": { $0.replacing(terms: .defaults) },
    "projects": { $0.replacing(projects: []) },
    "folders": { $0.replacing(folders: []) },
    "sites": { $0.replacing(sites: []) },
    "apps": { $0.replacing(apps: []) },
  ]
  private let neverReplaced: Set<String> = ["id"]

  @Test func theFixtureIsTheFileOfItsEncoding() throws {
    let bytes = try storedFixtureData()
    #expect(Config.encode(try Config.decode(bytes)) == bytes)
  }

  @Test func theFixtureIsValid() throws {
    let document = try storedFixture()
    #expect(Config.validate(document, current: Config.empty).isEmpty)
    #expect(Config.validate(document, current: document).isEmpty)
  }

  @Test func noStoredValueOfTheFixtureIsItsDefault() throws {
    let document = try storedFixture()
    let client = try firstClient(in: document)
    let bare = try bareClient()
    let pairs: [(name: String, fixture: Any, reference: Any)] = [
      ("document", document, Config.empty),
      ("settings", document.settings, GlobalSettings.defaults),
      ("client", client, bare),
      ("terms", client.terms, bare.terms),
    ]
    for pair in pairs {
      let defaults = stored(pair.reference)
      for (label, value) in stored(pair.fixture) {
        #expect(value != defaults[label], "\(pair.name).\(label) of the fixture is the default: change the fixture")
      }
    }
  }

  @Test func replacingNothingKeepsEveryValue() throws {
    let document = try storedFixture()
    let client = try firstClient(in: document)
    #expect(document.replacing() == document)
    #expect(client.replacing() == client)
  }

  @Test func aNamedValueIsTheValueGiven() throws {
    let document = try storedFixture()
    let client = try firstClient(in: document)
    #expect(document.replacing(settings: .defaults).settings == .defaults)
    #expect(document.replacing(clients: []).clients.isEmpty)
    #expect(document.replacing(ignoredFolders: ["/Users/example/other"]).ignoredFolders == ["/Users/example/other"])
    let shared = [ConfigSharedFolder(path: "/Users/example/other")]
    #expect(document.replacing(sharedFolders: shared).sharedFolders == shared)
    let site = SitePattern(host: "other.example", port: 3000, path: "/a")
    #expect(document.replacing(ignoredSites: [site]).ignoredSites == [site])
    #expect(document.replacing(ignoredApps: ["com.example.other"]).ignoredApps == ["com.example.other"])
    #expect(document.replacing(capture: .defaults).capture == .defaults)
    #expect(client.replacing(name: "Renamed client").name == "Renamed client")
    #expect(!client.replacing(archived: false).archived)
    #expect(client.replacing(terms: .defaults).terms == .defaults)
    #expect(client.replacing(projects: []).projects.isEmpty)
    #expect(client.replacing(folders: []).folders.isEmpty)
    let sites = [ConfigSite(site: site, projectID: nil)]
    #expect(client.replacing(sites: sites).sites == sites)
    let apps = [ConfigApp(bundleID: "com.example.other", projectID: nil)]
    #expect(client.replacing(apps: apps).apps == apps)
  }

  @Test func newSettingsKeepWhatIsRecordedAndTheRulesOfWindows() throws {
    let document = try storedFixture()
    let changed = document.replacing(settings: .defaults)
    #expect(changed.capture == document.capture)
    #expect(changed.ignoredSites == document.ignoredSites)
    #expect(changed.ignoredApps == document.ignoredApps)
    #expect(changed.clients.map(\.sites) == document.clients.map(\.sites))
    #expect(changed.clients.map(\.apps) == document.clients.map(\.apps))
  }

  @Test func aRowChangesOnlyItsValue() throws {
    let document = try storedFixture()
    let client = try firstClient(in: document)
    for (label, change) in documentChanges {
      #expect(
        changedLabels(from: document, to: change(document)) == [label],
        "replacing for \(label) must change that value and no other of ConfigDocument")
    }
    for (label, change) in clientChanges {
      #expect(
        changedLabels(from: client, to: change(client)) == [label],
        "replacing for \(label) must change that value and no other of ConfigClient")
    }
  }

  @Test func everyStoredValueHasARow() throws {
    let document = try storedFixture()
    let client = try firstClient(in: document)
    let documentLabels = Set(stored(document).keys)
    for label in documentLabels {
      #expect(
        documentChanges[label] != nil,
        "ConfigDocument.\(label) has no row: add it to replacing, to the fixture and to the table")
    }
    for label in documentChanges.keys {
      #expect(documentLabels.contains(label), "The table names \(label), which ConfigDocument does not store")
    }
    let clientLabels = Set(stored(client).keys)
    let clientRows = Set(clientChanges.keys).union(neverReplaced)
    for label in clientLabels {
      #expect(
        clientRows.contains(label),
        "ConfigClient.\(label) has no row: add it to replacing, to the fixture and to the table")
    }
    for label in clientRows {
      #expect(clientLabels.contains(label), "The table names \(label), which ConfigClient does not store")
    }
  }

  @Test func noStoredValueOfTheTwoTypesIsOptional() throws {
    let document = try storedFixture()
    let client = try firstClient(in: document)
    for label in optionalLabels(of: document) + optionalLabels(of: client) {
      Issue.record("\(label) is optional: give its replacing parameter a form that can set \"none\"")
    }
  }

  private func storedFixtureData() throws -> Data {
    try Data(contentsOf: Fixtures.url("config/stored/every-value.json"))
  }

  private func storedFixture() throws -> ConfigDocument {
    try Config.decode(storedFixtureData())
  }

  private func firstClient(in document: ConfigDocument) throws -> ConfigClient {
    try #require(document.clients.first)
  }

  private func bareClient() throws -> ConfigClient {
    let document = try readDocument(
      SampleYAML.tree("version: 1\nclients:\n  - id: bare-client\n    name: Bare client\n"))
    return try #require(document.clients.first)
  }

  private func stored(_ value: Any) -> [String: String] {
    Dictionary(
      uniqueKeysWithValues: Mirror(reflecting: value).children.compactMap { child in
        child.label.map { ($0, String(describing: child.value)) }
      })
  }

  private func optionalLabels(of value: Any) -> [String] {
    Mirror(reflecting: value).children.compactMap { child in
      Mirror(reflecting: child.value).displayStyle == .optional ? child.label : nil
    }
  }

  private func changedLabels(from before: Any, to after: Any) -> Set<String> {
    let old = stored(before)
    let new = stored(after)
    return Set(old.keys.filter { old[$0] != new[$0] })
  }
}
