import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct WindowRuleTests {
  private let day: LocalDay = "2026-03-10"
  private let clientA = Target.client(clientID: "client-a", projectID: nil)
  private let clientB = Target.client(clientID: "client-b", projectID: nil)
  private let unassigned = WindowDecision(target: .unassigned, rule: .none)

  private func history(_ yaml: String, from start: LocalDay = "2026-03-10") throws -> ConfigHistory {
    let document = try readDocument(SampleYAML.tree("version: 1\n" + yaml))
    return ConfigHistory(versions: [version(1, document, from: start)])
  }

  private func front(
    app: String = "com.example.editor", document: String? = nil, address: WebAddress? = nil
  ) -> WindowFront {
    .shown(
      ShownWindow(
        app: app, appName: nil, title: nil, document: document, documentKind: nil, address: address, webApp: nil))
  }

  private func address(_ text: String) throws -> WebAddress {
    try #require(WebAddress.stored(from: text))
  }

  private func site(_ text: String, in history: ConfigHistory) throws -> WindowDecision {
    history.decision(window: front(address: try address(text)), on: day)
  }

  private func clients(_ a: String, _ b: String = "") -> String {
    "clients:\n  - id: client-a\n    name: Client A\n\(a)  - id: client-b\n    name: Client B\n\(b)"
  }

  private func sites(_ hosts: String...) -> String {
    "    sites:\n" + hosts.map { "      - \($0)\n" }.joined()
  }

  @Test func aDocumentInAClientsFolderWinsOverASiteRule() throws {
    let history = try history(
      clients(
        "    folders:\n      - path: /work/a\n",
        sites("host: code.example") + "    apps:\n      - bundle: com.example.editor\n"))
    let window = front(document: "/work/a/notes.txt", address: try address("https://code.example/x"))
    #expect(
      history.decision(window: window, on: day) == WindowDecision(target: clientA, rule: .folder(path: "/work/a")))
  }

  @Test func aSiteRuleWinsOverAnAppRule() throws {
    let history = try history(
      clients(sites("host: code.example"), "    apps:\n      - bundle: com.example.editor\n"))
    let window = front(address: try address("https://code.example/x"))
    let expected = WindowDecision(target: clientA, rule: .site(SitePattern(host: "code.example", port: nil, path: nil)))
    #expect(history.decision(window: window, on: day) == expected)
  }

  @Test func anAppRuleDecidesWhenNothingElseMatches() throws {
    let history = try history(clients("", "    apps:\n      - bundle: com.example.editor\n"))
    #expect(
      history.decision(window: front(address: try address("https://other.example/")), on: day)
        == WindowDecision(target: clientB, rule: .app(bundleID: "com.example.editor")))
  }

  @Test func aFolderInFrontGetsTheClientOfTheRuleForThatFolderItself() throws {
    let history = try history(clients("    folders:\n      - path: /work/a\n"))
    let expected = WindowDecision(target: clientA, rule: .folder(path: "/work/a"))
    #expect(history.decision(window: front(document: "/work/a"), on: day) == expected)
    #expect(history.decision(window: front(document: "/work"), on: day) == unassigned)
  }

  @Test func theLongerHostDecides() throws {
    let history = try history(clients(sites("host: example"), sites("host: code.example")))
    #expect(try site("https://code.example/", in: history).target == clientB)
    #expect(try site("https://www.code.example/", in: history).target == clientB)
    #expect(try site("https://other.example/", in: history).target == clientA)
  }

  @Test func aPortDecidesBeforeNone() throws {
    let history = try history(
      clients(sites("host: localhost"), sites("host: localhost\n        port: 3000")))
    #expect(try site("http://localhost:3000/", in: history).target == clientB)
    #expect(try site("http://localhost:4000/", in: history).target == clientA)
  }

  @Test func theLongerPathDecides() throws {
    let history = try history(
      clients(sites("host: code.example\n        path: /a"), sites("host: code.example\n        path: /a/b")))
    #expect(try site("https://code.example/a/b/c", in: history).target == clientB)
    #expect(try site("https://code.example/a/c", in: history).target == clientA)
  }

  @Test func aHostMatchesTheHostsBelowItAndNotOneThatOnlyEndsTheSame() throws {
    let history = try history(clients(sites("host: code.example")))
    #expect(try site("https://a.b.code.example/", in: history).target == clientA)
    #expect(try site("https://mycode.example/", in: history) == unassigned)
    #expect(try site("https://example/", in: history) == unassigned)
  }

  @Test func aPathMatchesWholeNames() throws {
    let history = try history(clients(sites("host: code.example\n        path: /client-a")))
    #expect(try site("https://code.example/client-a", in: history).target == clientA)
    #expect(try site("https://code.example/client-a/x", in: history).target == clientA)
    #expect(try site("https://code.example/client-ab", in: history) == unassigned)
    #expect(try site("https://code.example/", in: history) == unassigned)
    #expect(try site("https://code.example", in: history) == unassigned)
  }

  @Test func aPathIsComparedAsItIsStored() throws {
    let encoded = try history(clients(sites("host: code.example\n        path: /caf%C3%A9")))
    #expect(try site("https://code.example/caf%C3%A9/x", in: encoded).target == clientA)
    #expect(try site("https://code.example/caf%c3%a9", in: encoded) == unassigned)
    let capital = try history(clients(sites("host: code.example\n        path: /Client-A")))
    #expect(try site("https://code.example/client-a", in: capital) == unassigned)
    #expect(try site("https://code.example/Client-A", in: capital).target == clientA)
  }

  @Test func aHostIsComparedInItsComparableForm() throws {
    let history = try history(clients(sites("host: code.example")))
    let written = WebAddress(scheme: "https", host: "Code.Example.", port: nil, path: nil)
    #expect(history.decision(window: front(address: written), on: day).target == clientA)
  }

  @Test func aPortIsComparedByTheOneTheAddressWouldUse() throws {
    let secure = try history(clients(sites("host: code.example\n        port: 443")))
    #expect(try site("https://code.example/", in: secure).target == clientA)
    #expect(try site("http://code.example/", in: secure) == unassigned)
    let plain = try history(clients(sites("host: code.example\n        port: 80")))
    #expect(try site("http://code.example/", in: plain).target == clientA)
    #expect(try site("https://code.example/", in: plain) == unassigned)
  }

  @Test func aBundleIdentifierMatchesWithoutRegardToLetterCase() throws {
    let history = try history(clients("    apps:\n      - bundle: Com.Example.Editor\n"))
    #expect(history.decision(window: front(app: "com.example.EDITOR"), on: day).target == clientA)
  }

  @Test func anIgnoredSiteAndAnIgnoredAppGiveTheTargetIgnored() throws {
    let history = try history("ignoredSites:\n  - host: video.example\nignoredApps:\n  - com.example.game\n")
    #expect(try site("https://video.example/x", in: history).target == .ignored)
    #expect(history.decision(window: front(app: "com.example.game"), on: day).target == .ignored)
  }

  @Test func aWindowThatIsWithheldOrNoneIsUnassignedWhateverTheRules() throws {
    let history = try history(clients("    folders:\n      - path: /work\n" + sites("host: code.example")))
    #expect(history.decision(window: .withheld, on: day) == unassigned)
    #expect(history.decision(window: .none, on: day) == unassigned)
  }

  @Test func aRuleNeverReachesADayBeforeItsVersionAndFollowsAppliesFrom() throws {
    let history = try history(clients(sites("host: code.example")), from: "2026-03-10")
    let window = front(address: try address("https://code.example/"))
    #expect(history.decision(window: window, on: "2026-03-09") == unassigned)
    #expect(history.decision(window: window, on: "2026-03-10").target == clientA)
    let moved = history.movingLatestChange(to: "2026-03-05")
    #expect(moved.decision(window: window, on: "2026-03-05").target == clientA)
    #expect(moved.decision(window: window, on: "2026-03-04") == unassigned)
  }

  @Test func anUndoneVersionsRulesDoNotCount() throws {
    let first = try readDocument(SampleYAML.tree("version: 1\n" + clients(sites("host: code.example"))))
    let second = try readDocument(SampleYAML.tree("version: 1\n" + clients("", sites("host: code.example"))))
    let history = ConfigHistory(versions: [
      version(1, first, from: "2026-03-01"), version(2, second, from: "2026-03-01", undone: true),
    ])
    #expect(try site("https://code.example/", in: history).target == clientA)
  }

  @Test func aSiteChangesClientFromTheDayOfItsVersion() throws {
    let first = try readDocument(SampleYAML.tree("version: 1\n" + clients(sites("host: code.example"))))
    let second = try readDocument(SampleYAML.tree("version: 1\n" + clients("", sites("host: code.example"))))
    let history = ConfigHistory(versions: [
      version(1, first, from: "2026-03-01"), version(2, second, from: "2026-03-10"),
    ])
    let window = front(address: try address("https://code.example/"))
    #expect(history.decision(window: window, on: "2026-03-09").target == clientA)
    #expect(history.decision(window: window, on: "2026-03-10").target == clientB)
  }

  @Test func aDocumentInASharedFolderIsUnassignedWithTheRuleOfTheSharedPath() throws {
    let history = try history(
      "sharedFolders:\n  - path: /work/shared\n"
        + clients("    folders:\n      - path: /work/shared/a\n", "    apps:\n      - bundle: com.example.editor\n"))
    let shared = WindowDecision(target: .unassigned, rule: .folder(path: "/work/shared"))
    #expect(history.decision(window: front(document: "/work/shared"), on: day) == shared)
    #expect(history.decision(window: front(document: "/work/shared/x.txt"), on: day) == shared)
    #expect(history.decision(window: front(app: "com.example.editor", document: "/work/shared/x"), on: day) == shared)
    #expect(
      history.decision(window: front(document: "/work/shared/a/x"), on: day)
        == WindowDecision(target: clientA, rule: .folder(path: "/work/shared/a")))
  }

  @Test func aFolderBecomesSharedFromTheDayOfItsVersion() throws {
    let before = try readDocument(
      SampleYAML.tree("version: 1\n" + clients("    folders:\n      - path: /work/shared\n")))
    let after = try readDocument(SampleYAML.tree("version: 1\nsharedFolders:\n  - path: /work/shared\n"))
    let history = ConfigHistory(versions: [
      version(1, before, from: "2026-03-01"), version(2, after, from: "2026-03-10"),
    ])
    let window = front(document: "/work/shared/x")
    #expect(history.decision(window: window, on: "2026-03-09").target == clientA)
    #expect(history.decision(window: window, on: "2026-03-10").target == .unassigned)
  }
}

@Suite struct WindowDecisionCodingTests {
  @Test(arguments: [
    WindowRule.none, .folder(path: "/work/shared"), .app(bundleID: "com.example.editor"),
    .site(SitePattern(host: "code.example", port: 8443, path: "/client-a")),
    .site(SitePattern(host: "code.example", port: nil, path: nil)),
  ])
  func eachRuleSurvivesEncodingAndDecodingInsideADecision(rule: WindowRule) throws {
    let decision = WindowDecision(target: .client(clientID: "client-a", projectID: "website"), rule: rule)
    let data = try JSONEncoder().encode(decision)
    #expect(try JSONDecoder().decode(WindowDecision.self, from: data) == decision)
  }
}

@Suite struct WindowRulePropertyTests {
  private static let hosts = ["example", "a.example", "b.a.example", "x.example", "c.b.a.example"]
  private static let ports: [Int?] = [nil, 443, 8080]
  private static let paths: [String?] = [nil, "/p", "/p/q", "/P"]
  private static let patterns = hosts.flatMap { host in
    ports.flatMap { port in paths.map { SitePattern(host: host, port: port, path: $0) } }
  }

  private func labels(_ host: String) -> [Substring] { host.split(separator: ".") }

  private func matches(_ pattern: SitePattern, _ address: WebAddress) -> Bool {
    guard let host = address.host, labels(host).suffix(labels(pattern.host).count) == labels(pattern.host)[...]
    else { return false }
    if let port = pattern.port, port != address.effectivePort { return false }
    guard let path = pattern.path else { return true }
    guard let stored = address.path else { return false }
    let names = path.split(separator: "/", omittingEmptySubsequences: false)
    return stored.split(separator: "/", omittingEmptySubsequences: false).starts(with: names)
  }

  private func specificity(_ pattern: SitePattern) -> [Int] {
    [labels(pattern.host).count, pattern.port == nil ? 0 : 1, pattern.path?.split(separator: "/").count ?? 0]
  }

  @Test(arguments: 0..<300 as Range<UInt64>)
  func theRuleThatDecidesMatchesAndNoMatchingRuleIsMoreSpecific(seed: UInt64) throws {
    var generator = SeededGenerator(seed: seed)
    let chosen = Self.patterns.filter { _ in Int.random(in: 0..<100, using: &generator) < 25 }
    let owners = chosen.map { ($0, Bool.random(using: &generator) ? "client-a" : "client-b") }
    let document = ConfigDocument(
      settings: .defaults,
      clients: ["client-a", "client-b"].map { id in
        client(id).replacing(
          sites: owners.filter { $0.1 == id }.map { ConfigSite(site: $0.0, projectID: nil) })
      },
      ignoredFolders: [], sharedFolders: [], ignoredSites: [], ignoredApps: [], capture: .defaults)
    let history = ConfigHistory(versions: [version(1, document, from: "2026-03-10")])
    for host in Self.hosts + ["z.example", "other.test"] {
      for port in Self.ports {
        for path in [nil, "/p", "/p/q/r", "/pq", "/P/x", "/"] as [String?] {
          let address = WebAddress(scheme: "https", host: host, port: port, path: path)
          let shown = ShownWindow(
            app: "com.example.editor", appName: nil, title: nil, document: nil, documentKind: nil,
            address: address, webApp: nil)
          let decision = history.decision(window: .shown(shown), on: "2026-03-10")
          let matching = chosen.filter { matches($0, address) }
          guard case .site(let decided) = decision.rule else {
            #expect(matching.isEmpty, "\(address)")
            continue
          }
          #expect(matching.contains(decided), "\(address)")
          #expect(
            !matching.contains { $0 != decided && specificity(decided).lexicographicallyPrecedes(specificity($0)) },
            "\(address)")
        }
      }
    }
  }
}
