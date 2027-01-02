import Foundation
import Testing
import TrackerConfig
import TrackerCore
import TrackerTestSupport

@Suite struct FixtureTests {
  @Test func theExampleGivesItsDocument() throws {
    let rate = Rate(perHour: 100, currency: "EUR")
    let terms = BillingTerms(
      rate: rate, agentBilled: true, agentRate: Rate(perHour: 50, currency: "EUR"), agentGrouping: .separate,
      attendedWaitBilled: true, attendedWaitLimitSeconds: nil, roundingStepMinutes: nil, roundingMode: .nearest)
    let expected = ConfigDocument(
      settings: GlobalSettings(
        idleAfterSeconds: 240, attendedWaitLimitSeconds: 900, readingSecondsPer1000Tokens: 180,
        readingLimitSeconds: 600, agentRunLimitSeconds: 7200, roundingStepMinutes: 15, roundingMode: .up),
      clients: [
        ConfigClient(
          id: "client-a", name: "Client A", archived: false, terms: terms,
          projects: [ConfigProject(id: "website", name: "Website", archived: false)],
          folders: [
            ConfigFolder(path: "/Users/example/work/client-a", projectID: nil),
            ConfigFolder(path: "/Users/example/work/client-a/site", projectID: "website"),
          ], sites: [], apps: []),
        ConfigClient(
          id: "client-b", name: "Client B", archived: true, terms: .defaults, projects: [], folders: [],
          sites: [], apps: []),
      ],
      ignoredFolders: ["/Users/example/play"],
      sharedFolders: [ConfigSharedFolder(path: "/Users/example/work/shared")],
      ignoredSites: [], ignoredApps: [], capture: .defaults)
    #expect(try document(readFixture("valid.yaml")) == expected)
  }

  @Test func aFileWithEveryKeyGivesItsDocumentAndIsWrittenBack() throws {
    let website = ConfigProject(id: "website", name: "Website", archived: true)
    func site(_ host: String, port: Int? = nil, path: String? = nil) -> SitePattern {
      SitePattern(host: host, port: port, path: path)
    }
    let expected = ConfigDocument(
      settings: GlobalSettings(
        idleAfterSeconds: 240, attendedWaitLimitSeconds: 600, readingSecondsPer1000Tokens: 120,
        readingLimitSeconds: 300, agentRunLimitSeconds: 3600, roundingStepMinutes: 6, roundingMode: .nearest),
      clients: [
        ConfigClient(
          id: "client-a", name: "Client A", archived: true,
          terms: BillingTerms(
            rate: Rate(perHour: 100, currency: "EUR"), agentBilled: false,
            agentRate: Rate(perHour: 50, currency: "EUR"), agentGrouping: .merged, attendedWaitBilled: false,
            attendedWaitLimitSeconds: 300, roundingStepMinutes: 10, roundingMode: RoundingMode.none),
          projects: [website],
          folders: [ConfigFolder(path: "/Users/example/work/client-a", projectID: "website")],
          sites: [
            ConfigSite(site: site("client-a.example"), projectID: nil),
            ConfigSite(site: site("code.example", path: "/client-a"), projectID: "website"),
            ConfigSite(site: site("localhost", port: 3000), projectID: nil),
            ConfigSite(site: site("code.example", port: 8443, path: "/client-a/Docs"), projectID: nil),
          ],
          apps: [
            ConfigApp(bundleID: "com.example.designtool", projectID: "website"),
            ConfigApp(bundleID: "com.example.Notes", projectID: nil),
          ])
      ],
      ignoredFolders: ["/Users/example/play"],
      sharedFolders: [ConfigSharedFolder(path: "/Users/example/work/shared")],
      ignoredSites: [site("video.example"), site("code.example", port: 443, path: "/play")],
      ignoredApps: ["com.example.game"],
      capture: CaptureSettings(
        windows: true, chromeTabs: true, excludedApps: ["com.example.chat"], excludedSites: ["bank.example"]))
    #expect(try document(readFixture("every-key.yaml")) == expected)
    #expect(try document(read(YAMLConfigCodec.write(Config.write(expected), firstLine: "#"))) == expected)
  }

  private static let places: [(ConfigIssueCode, [SourceMark])] = [
    (.syntax, [mark(5, 1)]), (.tooLarge, [mark(1, 1)]), (.tooDeep, [mark(6, 11)]), (.notOneDocument, [mark(2, 1)]),
    (.tagNotAllowed, [mark(4, 11)]), (.duplicateKey, [mark(6, 5)]),
    (.aliasNotAllowed, [mark(4, 11), mark(7, 15)]), (.unknownKey, [mark(5, 5)]), (.missingKey, [mark(3, 5)]),
    (.wrongType, [mark(2, 9)]),
    (.outOfRange, [mark(3, 21)]), (.invalidID, [mark(3, 9)]), (.duplicateID, [mark(5, 9)]),
    (.duplicateName, [mark(6, 11)]),
    (.invalidPath, [mark(3, 5)]), (.duplicatePath, [mark(4, 5)]), (.invalidAmount, [mark(5, 11)]),
    (.invalidCurrency, [mark(6, 15)]), (.currencyMissing, [mark(5, 11)]), (.unknownProject, [mark(7, 18)]),
    (.unsupportedVersion, [mark(1, 10)]), (.invalidHost, [mark(3, 11)]), (.invalidSitePath, [mark(4, 11)]),
    (.duplicateSite, [mark(10, 11)]), (.invalidBundle, [mark(3, 5)]), (.duplicateApp, [mark(10, 17)]),
  ]

  @Test(arguments: places)
  func eachCodeHasAFileThatGivesIt(code: ConfigIssueCode, places: [SourceMark]) throws {
    let found = allIssues(try readFixture("issues/\(code.rawValue).yaml"))
    #expect(Set(found.map(\.code)) == [code])
    #expect(found.map(\.mark) == places)
  }

  @Test func aMissingIdentifierIsFoundInAFile() throws {
    let current = try document(readFixture("valid.yaml"))
    let found = allIssues(try readFixture("issues/removedID.yaml"), current: current)
    #expect(found.map(\.code) == [.removedID, .removedID])
    #expect(found.map(\.path) == ["/clients/client-b", "/clients/client-a/projects/website"])
    #expect(found.map(\.mark) == [mark(3, 3), mark(3, 5)])
  }

  @Test func noFileIsWithoutATest() throws {
    let files = try FileManager.default.contentsOfDirectory(atPath: Fixtures.url("config/issues").path)
    #expect(Set(files) == Set((Self.places.map(\.0) + [.removedID]).map { "\($0.rawValue).yaml" }))
  }

  @Test(arguments: [
    ConfigIssueCode.syntax, .tooLarge, .tooDeep, .notOneDocument, .tagNotAllowed, .duplicateKey, .aliasNotAllowed,
  ])
  func theReadingOfTheTextRefusesWhatTheTreeCannotShow(code: ConfigIssueCode) throws {
    #expect(!issues(try readFixture("issues/\(code.rawValue).yaml")).isEmpty)
  }

  @Test func aClientNamedNoIsText() throws {
    let client = try #require(document(readFixture("traps/client-named-no.yaml")).clients.first)
    #expect([client.id, client.name] == ["no", "no"])
  }

  @Test func anIdentifierThatLooksLikeANumberIsText() throws {
    let client = try #require(document(readFixture("traps/id-1e3.yaml")).clients.first)
    #expect([client.id, client.name] == ["1e3", "007"])
  }

  @Test func aQuotedNumberIsNoNumber() throws {
    let found = allIssues(try readFixture("traps/quoted-number.yaml"))
    #expect(found.map(\.code) == [.wrongType])
    #expect(found.map(\.mark) == [mark(3, 21)])
  }

  @Test func aMergeKeyIsAnOrdinaryKey() throws {
    let found = allIssues(try readFixture("traps/merge-key.yaml"))
    #expect(found.map(\.code) == [.unknownKey])
    #expect(found.map(\.mark) == [mark(5, 5)])
  }
}
