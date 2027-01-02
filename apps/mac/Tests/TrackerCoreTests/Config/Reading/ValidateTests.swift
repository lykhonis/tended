import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct ValidateTests {
  @Test(arguments: 0..<300 as Range<UInt64>)
  func aValidDocumentHasNoIssue(seed: UInt64) {
    var random = RandomConfigs(generator: SeededGenerator(seed: seed))
    let document = random.document()
    #expect(Config.validate(document, current: document) == [])
  }

  @Test func aRateThatIsNoAmountIsAnIssue() throws {
    let tooFine = try #require(Decimal(string: "100.12345"))
    for perHour in [Decimal.nan, -1, tooFine, Decimal(sign: .plus, exponent: 100, significand: 1)] {
      #expect(
        found(document([client("a", terms(amount(perHour)))])) == [Found(.invalidAmount, "/clients/a/rate")])
      #expect(
        found(document([client("a", terms(amount(1), agentRate: amount(perHour)))]))
          == [Found(.invalidAmount, "/clients/a/agentRate")])
    }
  }

  @Test(arguments: ["", "/", "work", "/work/", "/work/../a"])
  func aFolderThatIsNoPathIsAnIssue(path: String) {
    let folder = ConfigFolder(path: path, projectID: nil)
    #expect(found(document([client("a", folders: [folder])])) == [Found(.invalidPath, "/clients/a/folders/0/path")])
    #expect(found(document(ignoredFolders: [path])) == [Found(.invalidPath, "/ignoredFolders/0")])
    #expect(found(document(sharedFolders: [path])) == [Found(.invalidPath, "/sharedFolders/0/path")])
  }

  @Test func theRatesOfAClientHaveOneCurrency() {
    #expect(
      found(document([client("a", terms(amount(100, "EUR"), agentRate: amount(50, "USD")))]))
        == [Found(.invalidCurrency, "/clients/a/currency")])
  }

  @Test(arguments: [("HKD", "H\u{212A}D"), ("H\u{212A}D", "HKD"), ("EUR", "ABC"), ("EUR", "")])
  func theCurrencyOfTheAgentRateIsChecked(currency: String, agentCurrency: String) {
    let codes = found(document([client("a", terms(amount(100, currency), agentRate: amount(50, agentCurrency)))]))
    #expect(!codes.isEmpty && codes.allSatisfy { $0 == Found(.invalidCurrency, "/clients/a/currency") })
  }

  @Test func anAgentRateNeedsARate() {
    #expect(
      found(document([client("a", terms(agentRate: amount(50)))])) == [Found(.missingKey, "/clients/a/rate")])
  }

  @Test func theOtherRulesHoldForADocumentToo() {
    #expect(
      found(document(settings: .defaults.with(idleAfterSeconds: 119))) == [
        Found(.outOfRange, "/settings/idleAfterSeconds")
      ])
    #expect(
      found(document([client("a", terms(roundingStepMinutes: 61))])) == [
        Found(.outOfRange, "/clients/a/roundingStepMinutes")
      ])
    #expect(found(document([client("a", terms(amount(1, "ABC")))])) == [Found(.invalidCurrency, "/clients/a/currency")])
    #expect(found(document([client("A")])) == [Found(.invalidID, "/clients/0/id")])
    #expect(found(document([client("a", name: "")])) == [Found(.outOfRange, "/clients/a/name")])
    #expect(
      found(document([client("a", name: "A"), client("a", name: "B")])) == [Found(.duplicateID, "/clients/a/id")])
    #expect(
      found(document([client("a", name: "A"), client("b", name: "A")])) == [Found(.duplicateName, "/clients/b/name")])
    #expect(found(document(ignoredFolders: ["/a", "/a"])) == [Found(.duplicatePath, "/ignoredFolders/~1a")])
    #expect(found(document(sharedFolders: ["/a", "/a"])) == [Found(.duplicatePath, "/sharedFolders/~1a/path")])
    let folder = ConfigFolder(path: "/a", projectID: "p")
    #expect(
      found(document([client("a", folders: [folder])])) == [Found(.unknownProject, "/clients/a/folders/~1a/project")])
  }

  @Test func theRulesOfSitesAppsAndCaptureHoldForADocumentToo() {
    func site(_ host: String, port: Int? = nil, path: String? = nil, project: String? = nil) -> ConfigSite {
      ConfigSite(site: SitePattern(host: host, port: port, path: path), projectID: project)
    }
    func rules(_ sites: [ConfigSite] = [], apps: [ConfigApp] = []) -> ConfigDocument {
      document([client("a").replacing(sites: sites, apps: apps)])
    }
    func capture(apps: [String] = [], sites: [String] = []) -> ConfigDocument {
      document().replacing(capture: .defaults.replacing(excludedApps: apps, excludedSites: sites))
    }
    let game = ConfigApp(bundleID: "com.example.game", projectID: nil)
    let wrong: [(ConfigDocument, Found)] = [
      (rules([site("")]), Found(.invalidHost, "/clients/a/sites/0/host")),
      (rules([site("x.example", port: 0)]), Found(.outOfRange, "/clients/a/sites/x.example/port")),
      (rules([site("x.example", port: -1)]), Found(.wrongType, "/clients/a/sites/x.example/port")),
      (rules([site("x.example", path: "")]), Found(.invalidSitePath, "/clients/a/sites/x.example/path")),
      (rules([site("x.example", project: "p")]), Found(.unknownProject, "/clients/a/sites/x.example/project")),
      (
        rules([site("x.example", port: 1, path: "/a")]).replacing(ignoredSites: [
          SitePattern(host: "x.example", port: 1, path: "/a")
        ]), Found(.duplicateSite, "/ignoredSites/x.example:1~1a/host")
      ),
      (rules(apps: [ConfigApp(bundleID: "a b", projectID: nil)]), Found(.invalidBundle, "/clients/a/apps/0/bundle")),
      (
        rules(apps: [ConfigApp(bundleID: "com.example.x", projectID: "p")]),
        Found(.unknownProject, "/clients/a/apps/com.example.x/project")
      ),
      (
        rules(apps: [game]).replacing(ignoredApps: ["com.example.Game"]),
        Found(.duplicateApp, "/ignoredApps/com.example.Game")
      ),
      (capture(apps: ["a", "A"]), Found(.duplicateApp, "/capture/excludedApps/A")),
      (capture(sites: ["a", "a"]), Found(.duplicateSite, "/capture/excludedSites/a")),
      (capture(sites: ["Bank.example"]), Found(.invalidHost, "/capture/excludedSites/0")),
    ]
    for (document, issue) in wrong { #expect(found(document) == [issue]) }
  }

  private struct Found: Equatable {
    let code: ConfigIssueCode
    let path: String

    init(_ code: ConfigIssueCode, _ path: String) {
      self.code = code
      self.path = path
    }
  }

  private func found(_ document: ConfigDocument) -> [Found] {
    Config.validate(document, current: Config.empty).map { Found($0.code, $0.path) }
  }
}
