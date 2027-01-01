import Foundation
import Testing
import TrackerTestSupport

@testable import TrackerCore

@Suite struct ConfigChangesTests {
  @Test func aRateIsShownAtItsValue() {
    let changes = Config.changes(
      from: document([client("client-a", terms(amount(Decimal(string: "100.00") ?? 0)))]),
      to: document([client("client-a", terms(amount(Decimal(string: "110.2500") ?? 0)))]))
    #expect(changes == [ConfigChange(path: "/clients/client-a/rate", before: "100", after: "110.25")])
  }

  @Test func eachPartOfThePriceIsAChangeOfItsOwn() {
    let changes = Config.changes(
      from: document([client("client-a")]),
      to: document([client("client-a", terms(amount(100, "USD"), agentRate: amount(50, "USD")))]))
    #expect(
      changes == [
        ConfigChange(path: "/clients/client-a/rate", before: nil, after: "100"),
        ConfigChange(path: "/clients/client-a/currency", before: nil, after: "USD"),
        ConfigChange(path: "/clients/client-a/agentRate", before: nil, after: "50"),
      ])
  }

  @Test func settingsAndTermsAreShownAsTheFileWritesThem() {
    let changes = Config.changes(
      from: document([client("client-a", terms(roundingStepMinutes: 6))]),
      to: document(
        settings: GlobalSettings.defaults.with(idleAfterSeconds: 240, roundingMode: .nearest),
        [client("client-a", name: "Other", archived: true, terms(agentBilled: false, agentGrouping: .merged))]))
    #expect(
      changes == [
        ConfigChange(path: "/settings/idleAfterSeconds", before: "180", after: "240"),
        ConfigChange(path: "/settings/roundingMode", before: "up", after: "nearest"),
        ConfigChange(path: "/clients/client-a/name", before: "Name of client-a", after: "Other"),
        ConfigChange(path: "/clients/client-a/archived", before: "false", after: "true"),
        ConfigChange(path: "/clients/client-a/agentBilled", before: "true", after: "false"),
        ConfigChange(path: "/clients/client-a/agentGrouping", before: "separate", after: "merged"),
        ConfigChange(path: "/clients/client-a/roundingStepMinutes", before: "6", after: nil),
      ])
  }

  @Test func whatIsAddedHasNoValueBeforeAndWhatIsRemovedNoneAfter() {
    let added = document(
      [
        client(
          "client-b", terms(agentBilled: false),
          projects: [ConfigProject(id: "website", name: "Website", archived: false)],
          folders: [ConfigFolder(path: "/work/b", projectID: "website")])
      ], ignoredFolders: ["/play/a~b"])
    let changes = Config.changes(from: Config.empty, to: added)
    #expect(
      changes == [
        ConfigChange(path: "/clients/client-b/name", before: nil, after: "Name of client-b"),
        ConfigChange(path: "/clients/client-b/agentBilled", before: nil, after: "false"),
        ConfigChange(path: "/clients/client-b/projects/website/name", before: nil, after: "Website"),
        ConfigChange(path: "/clients/client-b/folders/~1work~1b/path", before: nil, after: "/work/b"),
        ConfigChange(path: "/clients/client-b/folders/~1work~1b/project", before: nil, after: "website"),
        ConfigChange(path: "/ignoredFolders/~1play~1a~0b", before: nil, after: "/play/a~b"),
      ])
    #expect(
      Config.changes(from: added, to: Config.empty)
        == changes.map { ConfigChange(path: $0.path, before: $0.after, after: $0.before) })
  }

  @Test func aSharedFolderAddedOrRemovedIsOneChange() {
    let one = document(sharedFolders: ["/work/shared"])
    let two = document(sharedFolders: ["/work/library", "/work/shared"])
    #expect(
      Config.changes(from: one, to: two) == [
        ConfigChange(path: "/sharedFolders/~1work~1library/path", before: nil, after: "/work/library")
      ])
    #expect(
      Config.changes(from: two, to: one) == [
        ConfigChange(path: "/sharedFolders/~1work~1library/path", before: "/work/library", after: nil)
      ])
  }

  @Test func aFolderOfAClientThatBecomesSharedIsTwoChanges() {
    let own = document([client("client-a", folders: [ConfigFolder(path: "/work", projectID: nil)])])
    #expect(
      Config.changes(from: own, to: document([client("client-a")], sharedFolders: ["/work"])) == [
        ConfigChange(path: "/clients/client-a/folders/~1work/path", before: "/work", after: nil),
        ConfigChange(path: "/sharedFolders/~1work/path", before: nil, after: "/work"),
      ])
  }

  @Test func everySlashOfAPathIsEscaped() {
    let changes = Config.changes(from: Config.empty, to: document(ignoredFolders: ["/play/\u{301}x"]))
    #expect(changes.map(\.path) == ["/ignoredFolders/~1play~1\u{301}x"])
  }

  @Test func anotherOrderIsNoChange() {
    let one = document([client("client-a"), client("client-b")], ignoredFolders: ["/x", "/y"])
    let other = document([client("client-b"), client("client-a")], ignoredFolders: ["/y", "/x"])
    #expect(Config.changes(from: one, to: other).isEmpty)
  }

  /// Documents next to each other differ in a few values only, so one that is left out cannot hide among others.
  @Test(arguments: 0..<300 as Range<UInt64>)
  func everyDifferenceIsShownOnce(seed: UInt64) {
    var random = RandomConfigs(generator: SeededGenerator(seed: seed))
    let documents = [Config.empty] + random.versions().map(\.document)
    for (from, to) in zip(documents, documents.dropFirst()) {
      #expect(Config.changes(from: to, to: to).isEmpty)
      let changes = Config.changes(from: from, to: to)
      #expect(changes.isEmpty == (from == to))
      #expect(Set(changes.map(\.path)).count == changes.count)
      #expect(changes.allSatisfy { $0.before != $0.after })
      #expect(Set(Config.changes(from: to, to: from).map(\.path)) == Set(changes.map(\.path)))
    }
  }

  struct Difference: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let from: ConfigDocument
    let to: ConfigDocument
    let changes: [ConfigChange]
  }

  private static func rules(sites: [ConfigSite] = [], apps: [ConfigApp] = []) -> ConfigDocument {
    document([client("client-a").replacing(sites: sites, apps: apps)])
  }

  private static func site(
    _ host: String, port: Int? = nil, path: String? = nil, project: String? = nil
  ) -> ConfigSite {
    ConfigSite(site: SitePattern(host: host, port: port, path: path), projectID: project)
  }

  private static func capture(
    windows: Bool = false, chromeTabs: Bool = false, apps: [String] = [], sites: [String] = []
  ) -> ConfigDocument {
    Config.empty.replacing(
      capture: CaptureSettings(windows: windows, chromeTabs: chromeTabs, excludedApps: apps, excludedSites: sites))
  }

  private static let differences = [
    Difference(
      testDescription: "a site rule is added", from: rules(),
      to: rules(sites: [site("code.example", port: 8443, path: "/client-a", project: "website")]),
      changes: [
        ConfigChange(
          path: "/clients/client-a/sites/code.example:8443~1client-a/host", before: nil, after: "code.example"),
        ConfigChange(path: "/clients/client-a/sites/code.example:8443~1client-a/port", before: nil, after: "8443"),
        ConfigChange(
          path: "/clients/client-a/sites/code.example:8443~1client-a/path", before: nil, after: "/client-a"),
        ConfigChange(
          path: "/clients/client-a/sites/code.example:8443~1client-a/project", before: nil, after: "website"),
      ]),
    Difference(
      testDescription: "a site rule has another project", from: rules(sites: [site("code.example", project: "app")]),
      to: rules(sites: [site("code.example")]),
      changes: [ConfigChange(path: "/clients/client-a/sites/code.example/project", before: "app", after: nil)]),
    Difference(
      testDescription: "a site rule has another port", from: rules(sites: [site("localhost", port: 3000)]),
      to: rules(sites: [site("localhost")]),
      changes: [
        ConfigChange(path: "/clients/client-a/sites/localhost/host", before: nil, after: "localhost"),
        ConfigChange(path: "/clients/client-a/sites/localhost:3000/host", before: "localhost", after: nil),
        ConfigChange(path: "/clients/client-a/sites/localhost:3000/port", before: "3000", after: nil),
      ]),
    Difference(
      testDescription: "an app rule is added", from: rules(),
      to: rules(apps: [ConfigApp(bundleID: "com.example.designtool", projectID: "website")]),
      changes: [
        ConfigChange(
          path: "/clients/client-a/apps/com.example.designtool/bundle", before: nil, after: "com.example.designtool"),
        ConfigChange(path: "/clients/client-a/apps/com.example.designtool/project", before: nil, after: "website"),
      ]),
    Difference(
      testDescription: "an ignored site is added", from: Config.empty,
      to: Config.empty.replacing(ignoredSites: [SitePattern(host: "code.example", port: nil, path: "/play")]),
      changes: [ConfigChange(path: "/ignoredSites/code.example~1play", before: nil, after: "code.example/play")]),
    Difference(
      testDescription: "an ignored app is added", from: Config.empty,
      to: Config.empty.replacing(ignoredApps: ["com.example.game"]),
      changes: [ConfigChange(path: "/ignoredApps/com.example.game", before: nil, after: "com.example.game")]),
    Difference(
      testDescription: "both switches go on", from: capture(), to: capture(windows: true, chromeTabs: true),
      changes: [
        ConfigChange(path: "/capture/windows", before: "false", after: "true"),
        ConfigChange(path: "/capture/chromeTabs", before: "false", after: "true"),
      ]),
    Difference(
      testDescription: "an app is excluded", from: capture(), to: capture(apps: ["com.example.chat"]),
      changes: [ConfigChange(path: "/capture/excludedApps/com.example.chat", before: nil, after: "com.example.chat")]),
    Difference(
      testDescription: "a site is excluded", from: capture(), to: capture(sites: ["bank.example"]),
      changes: [ConfigChange(path: "/capture/excludedSites/bank.example", before: nil, after: "bank.example")]),
  ]

  @Test(arguments: differences) func aRuleOrACaptureValueThatDiffersIsAChange(_ difference: Difference) {
    #expect(Config.changes(from: difference.from, to: difference.to) == difference.changes)
    let back = Config.changes(from: difference.to, to: difference.from)
    #expect(
      Set(back.map(\.path)) == Set(difference.changes.map(\.path)) && back.count == difference.changes.count)
    for change in difference.changes {
      #expect(back.contains(ConfigChange(path: change.path, before: change.after, after: change.before)))
    }
  }

  @Test(arguments: differences) func aVersionThatDiffersOnlyThereIsTheLatestChange(_ difference: Difference) {
    let history = ConfigHistory(versions: [
      version(1, difference.from, from: "2026-01-01"), version(2, difference.to, from: "2026-01-02"),
      version(3, difference.to, from: "2026-01-03"),
    ])
    #expect(history.latestChange?.version.version == 2)
    #expect(history.latestChange?.changes == difference.changes)
  }

  @Test(arguments: 0..<300 as Range<UInt64>)
  func documentsThatDifferInOneOfTheRulesOrCaptureValuesHaveAChangeThere(seed: UInt64) {
    var random = RandomCapture(generator: SeededGenerator(seed: seed))
    let document = random.document()
    for part in RulePart.allCases {
      let other = part.replaced(in: document, by: random.document())
      let changes = Config.changes(from: document, to: other)
      #expect(changes.isEmpty == (document == other), "\(part)")
      #expect(changes.allSatisfy { $0.before != $0.after && part.holds($0.path) }, "\(part)")
      #expect(Set(changes.map(\.path)).count == changes.count, "\(part)")
    }
  }

  @Test(arguments: [
    (ConfigChange(path: "/capture/windows", before: "false", after: "true"), CaptureWideningKind.source(.windows)),
    (ConfigChange(path: "/capture/chromeTabs", before: "false", after: "true"), .source(.chromeTabs)),
    (
      ConfigChange(path: "/capture/excludedApps/com.example.chat", before: "com.example.chat", after: nil),
      .app(bundleID: "com.example.chat")
    ),
    (
      ConfigChange(path: "/capture/excludedSites/bank.example", before: "bank.example", after: nil),
      .site(host: "bank.example")
    ),
  ])
  func aChangeThatWidensSaysWhat(change: ConfigChange, kind: CaptureWideningKind) {
    #expect(change.captureWidening == kind)
  }

  @Test(
    arguments: [
      ("/capture/windows", "false", "true", true), ("/capture/windows", "true", "false", false),
      ("/capture/chromeTabs", "false", "true", true), ("/capture/chromeTabs", "true", "false", false),
      ("/capture/excludedApps/com.example.chat", "com.example.chat", nil, true),
      ("/capture/excludedApps/com.example.chat", nil, "com.example.chat", false),
      ("/capture/excludedSites/bank.example", "bank.example", nil, true),
      ("/capture/excludedSites/bank.example", nil, "bank.example", false),
      ("/settings/idleAfterSeconds", "180", "240", false), ("/clients/capture/archived", "false", "true", false),
      ("/clients/windows/agentBilled", "false", "true", false), ("/clients/client-a/rate", "100", nil, false),
      ("/clients/client-a/sites/bank.example/host", "bank.example", nil, false),
      ("/ignoredSites/bank.example", "bank.example", nil, false),
      ("/ignoredApps/com.example.game", "com.example.game", nil, false),
      ("/ignoredFolders/~1capture~1windows", nil, "true", false),
    ] as [(String, String?, String?, Bool)])
  func onlyASwitchThatGoesOnAndAnExclusionThatGoesWiden(path: String, before: String?, after: String?, widens: Bool) {
    let change = ConfigChange(path: path, before: before, after: after)
    #expect(change.widensCapture == widens)
    #expect(change.hasStartDay == !path.hasPrefix("/capture/"))
  }

  @Test func aPathIsSplitAndItsPartsAreReadBack() {
    #expect(
      Config.pathParts("/clients/client-b/folders/~1work~1b/path") == [
        "clients", "client-b", "folders", "/work/b", "path",
      ])
    #expect(Config.pathParts("/a/~01") == ["a", "~1"])
    #expect(Config.pathParts("/~0~1") == ["~/"])
  }

  @Test(arguments: 0..<300 as Range<UInt64>)
  func thePartsOfAMadePathAreGivenBack(seed: UInt64) {
    var generator = SeededGenerator(seed: seed)
    let scalars = Array("ab/~01 ü\u{301}".unicodeScalars)
    let parts = (0..<Int.random(in: 0...5, using: &generator)).map { _ in
      var part = String.UnicodeScalarView()
      for _ in 0..<Int.random(in: 0...6, using: &generator) {
        part.append(scalars.randomElement(using: &generator) ?? "a")
      }
      return String(part)
    }
    #expect(Config.pathParts(Config.path(parts)) == parts)
  }
}

enum RulePart: CaseIterable {
  case sites, apps, ignoredSites, ignoredApps, windows, chromeTabs, excludedApps, excludedSites

  func replaced(in document: ConfigDocument, by other: ConfigDocument) -> ConfigDocument {
    switch self {
    case .sites:
      document.replacing(clients: zip(document.clients, other.clients).map { $0.replacing(sites: $1.sites) })
    case .apps:
      document.replacing(clients: zip(document.clients, other.clients).map { $0.replacing(apps: $1.apps) })
    case .ignoredSites: document.replacing(ignoredSites: other.ignoredSites)
    case .ignoredApps: document.replacing(ignoredApps: other.ignoredApps)
    case .windows: document.replacing(capture: document.capture.replacing(windows: other.capture.windows))
    case .chromeTabs: document.replacing(capture: document.capture.replacing(chromeTabs: other.capture.chromeTabs))
    case .excludedApps:
      document.replacing(capture: document.capture.replacing(excludedApps: other.capture.excludedApps))
    case .excludedSites:
      document.replacing(capture: document.capture.replacing(excludedSites: other.capture.excludedSites))
    }
  }

  func holds(_ path: String) -> Bool {
    let parts = Config.pathParts(path)
    return switch self {
    case .sites: parts.count == 5 && parts[0] == "clients" && parts[2] == "sites"
    case .apps: parts.count == 5 && parts[0] == "clients" && parts[2] == "apps"
    case .ignoredSites: parts.count == 2 && parts[0] == "ignoredSites"
    case .ignoredApps: parts.count == 2 && parts[0] == "ignoredApps"
    case .windows: parts == ["capture", "windows"]
    case .chromeTabs: parts == ["capture", "chromeTabs"]
    case .excludedApps: parts.count == 3 && parts.starts(with: ["capture", "excludedApps"])
    case .excludedSites: parts.count == 3 && parts.starts(with: ["capture", "excludedSites"])
    }
  }
}

struct RandomCapture<Generator: RandomNumberGenerator> {
  var generator: Generator

  private static var sites: [SitePattern] {
    [
      SitePattern(host: "client-a.example", port: nil, path: nil),
      SitePattern(host: "code.example", port: nil, path: nil),
      SitePattern(host: "code.example", port: nil, path: "/client-a"),
      SitePattern(host: "code.example", port: 443, path: "/client-a"),
      SitePattern(host: "localhost", port: 3000, path: nil),
      SitePattern(host: "localhost", port: 8080, path: nil),
    ]
  }
  private static var apps: [String] { ["com.example.designtool", "com.example.game", "com.example.chat"] }
  private static var hosts: [String] { ["bank.example", "mail.example", "code.example"] }

  mutating func chance(_ percent: Int) -> Bool { Int.random(in: 0..<100, using: &generator) < percent }

  private mutating func some<Item>(_ items: [Item]) -> [Item] { items.filter { _ in chance(40) } }

  mutating func capture() -> CaptureSettings {
    CaptureSettings(
      windows: chance(50), chromeTabs: chance(50), excludedApps: some(Self.apps), excludedSites: some(Self.hosts))
  }

  mutating func document() -> ConfigDocument {
    let clients = ["client-a", "client-b"].map { id in
      client(id).replacing(
        sites: some(Self.sites).map { ConfigSite(site: $0, projectID: chance(50) ? "website" : nil) },
        apps: some(Self.apps).map { ConfigApp(bundleID: $0, projectID: chance(50) ? "website" : nil) })
    }
    return Config.empty.replacing(
      clients: clients, ignoredSites: some(Self.sites), ignoredApps: some(Self.apps), capture: capture())
  }
}
