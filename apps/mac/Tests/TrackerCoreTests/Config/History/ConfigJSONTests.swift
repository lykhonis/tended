import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct ConfigJSONTests {
  @Test(arguments: 0..<500 as Range<UInt64>)
  func decodingWhatWasEncodedGivesTheSameDocument(seed: UInt64) throws {
    var random = RandomConfigs(generator: SeededGenerator(seed: seed))
    let document = random.document()
    #expect(try Config.decode(Config.encode(document)) == document)
  }

  @Test(arguments: ["100.1234", "0.1", "0.0001", "0", "1234567890123456789012345678.9012"])
  func aRateStaysExact(text: String) throws {
    let perHour = try #require(Decimal(string: text))
    let decoded = try Config.decode(
      Config.encode(document([client("client-a", terms(amount(perHour), agentRate: amount(perHour)))])))
    #expect(decoded.clients.first?.terms.rate?.perHour == perHour)
    #expect(decoded.clients.first?.terms.rate?.perHour.description == text)
    #expect(decoded.clients.first?.terms.agentRate?.perHour == perHour)
  }

  @Test func equalDocumentsGiveTheSameBytes() {
    let whole = document([client("client-a", terms(amount(100)))])
    let zeros = document([client("client-a", terms(amount(Decimal(string: "100.00") ?? 0)))])
    #expect(Config.encode(whole) == Config.encode(whole))
    #expect(Config.encode(whole) == Config.encode(zeros))
  }

  /// Every key and every raw value of a stored document. These bytes must stay readable and must stay what is written.
  private static let everyKeyAndRawValue =
    #"{"capture":{"chromeTabs":true,"excludedApps":["com.example.chat"],"excludedSites":["bank.example"],"windows":true},"#
    + #""clients":[{"apps":[{"bundleID":"com.example.designtool","projectID":"website"}],"archived":true,"#
    + #""folders":[{"path":"/work/a","projectID":"website"}],"id":"client-a","#
    + #""name":"Client A","projects":[{"archived":true,"id":"website","name":"Website"}],"#
    + #""sites":[{"projectID":"website","site":{"host":"code.example","path":"/client-a","port":8443}}],"#
    + #""terms":{"agentBilled":false,"agentGrouping":"merged","agentRate":{"currency":"USD","perHour":50.5},"#
    + #""attendedWaitBilled":false,"attendedWaitLimitSeconds":300,"rate":{"currency":"USD","perHour":100.1234},"#
    + #""roundingMode":"nearest","roundingStepMinutes":6}},"#
    + #"{"apps":[],"archived":false,"folders":[],"id":"client-b","name":"Client B","projects":[],"sites":[],"#
    + #""terms":{"agentBilled":true,"agentGrouping":"separate","agentRate":null,"attendedWaitBilled":true,"#
    + #""attendedWaitLimitSeconds":null,"rate":null,"roundingMode":"up","roundingStepMinutes":null}}],"#
    + #""ignoredApps":["com.example.game"],"ignoredFolders":["/play"],"#
    + #""ignoredSites":[{"host":"video.example","path":null,"port":null}],"#
    + #""settings":{"agentRunLimitSeconds":3600,"attendedWaitLimitSeconds":500,"idleAfterSeconds":240,"#
    + #""readingLimitSeconds":400,"readingSecondsPer1000Tokens":100,"roundingMode":"none","roundingStepMinutes":10},"#
    + #""sharedFolders":[{"path":"/work/shared"}]}"#

  /// Documents of this form are stored and never rewritten, so this text never changes.
  private static let storedBeforeWindows =
    #"{"clients":[{"archived":true,"folders":[{"path":"/work/a","projectID":"website"}],"id":"client-a","#
    + #""name":"Client A","projects":[{"archived":true,"id":"website","name":"Website"}],"#
    + #""terms":{"agentBilled":false,"agentGrouping":"merged","agentRate":{"currency":"USD","perHour":50.5},"#
    + #""attendedWaitBilled":false,"attendedWaitLimitSeconds":300,"rate":{"currency":"USD","perHour":100.1234},"#
    + #""roundingMode":"nearest","roundingStepMinutes":6}},"#
    + #"{"archived":false,"folders":[],"id":"client-b","name":"Client B","projects":[],"#
    + #""terms":{"agentBilled":true,"agentGrouping":"separate","agentRate":null,"attendedWaitBilled":true,"#
    + #""attendedWaitLimitSeconds":null,"rate":null,"roundingMode":"up","roundingStepMinutes":null}}],"#
    + #""ignoredFolders":["/play"],"#
    + #""settings":{"agentRunLimitSeconds":3600,"attendedWaitLimitSeconds":500,"idleAfterSeconds":240,"#
    + #""readingLimitSeconds":400,"readingSecondsPer1000Tokens":100,"roundingMode":"none","roundingStepMinutes":10},"#
    + #""sharedFolders":[{"path":"/work/shared"}]}"#

  private static let everyOptionalValueNull =
    #"{"capture":{"chromeTabs":false,"excludedApps":[],"excludedSites":[],"windows":false},"#
    + #""clients":[{"apps":[],"archived":false,"folders":[{"path":"/work/a","projectID":null}],"id":"client-a","#
    + #""name":"Client A","projects":[],"sites":[],"#
    + #""terms":{"agentBilled":true,"agentGrouping":"separate","agentRate":null,"#
    + #""attendedWaitBilled":true,"attendedWaitLimitSeconds":null,"rate":null,"#
    + #""roundingMode":null,"roundingStepMinutes":null}}],"ignoredApps":[],"ignoredFolders":[],"ignoredSites":[],"#
    + #""settings":{"agentRunLimitSeconds":7200,"attendedWaitLimitSeconds":900,"idleAfterSeconds":180,"#
    + #""readingLimitSeconds":600,"readingSecondsPer1000Tokens":180,"roundingMode":"up","roundingStepMinutes":15},"#
    + #""sharedFolders":[]}"#

  @Test func aStoredDocumentWithEveryKeyAndRawValueIsReadAndWrittenExactly() throws {
    let expected = ConfigDocument(
      settings: GlobalSettings(
        idleAfterSeconds: 240, attendedWaitLimitSeconds: 500, readingSecondsPer1000Tokens: 100,
        readingLimitSeconds: 400, agentRunLimitSeconds: 3600, roundingStepMinutes: 10, roundingMode: .none),
      clients: [
        ConfigClient(
          id: "client-a", name: "Client A", archived: true,
          terms: BillingTerms(
            rate: amount(try #require(Decimal(string: "100.1234")), "USD"), agentBilled: false,
            agentRate: amount(try #require(Decimal(string: "50.5")), "USD"), agentGrouping: .merged,
            attendedWaitBilled: false, attendedWaitLimitSeconds: 300, roundingStepMinutes: 6, roundingMode: .nearest),
          projects: [ConfigProject(id: "website", name: "Website", archived: true)],
          folders: [ConfigFolder(path: "/work/a", projectID: "website")],
          sites: [
            ConfigSite(site: SitePattern(host: "code.example", port: 8443, path: "/client-a"), projectID: "website")
          ],
          apps: [ConfigApp(bundleID: "com.example.designtool", projectID: "website")]),
        client("client-b", name: "Client B", terms(roundingMode: .up)),
      ],
      ignoredFolders: ["/play"], sharedFolders: [ConfigSharedFolder(path: "/work/shared")],
      ignoredSites: [SitePattern(host: "video.example", port: nil, path: nil)], ignoredApps: ["com.example.game"],
      capture: CaptureSettings(
        windows: true, chromeTabs: true, excludedApps: ["com.example.chat"], excludedSites: ["bank.example"]))
    #expect(try Config.decode(Data(Self.everyKeyAndRawValue.utf8)) == expected)
    #expect(String(decoding: Config.encode(expected), as: UTF8.self) == Self.everyKeyAndRawValue)
  }

  @Test func aStoredDocumentWithoutOptionalValuesHoldsThemAsNull() throws {
    let expected = document([
      client("client-a", name: "Client A", folders: [ConfigFolder(path: "/work/a", projectID: nil)])
    ])
    #expect(try Config.decode(Data(Self.everyOptionalValueNull.utf8)) == expected)
    #expect(String(decoding: Config.encode(expected), as: UTF8.self) == Self.everyOptionalValueNull)
  }

  @Test(arguments: [
    #","agentRate":null"#, #","attendedWaitLimitSeconds":null"#, #","rate":null"#, #","roundingMode":null"#,
    #","roundingStepMinutes":null"#, #","projectID":null"#,
  ])
  func aMissingOptionalKeyIsAnError(entry: String) throws {
    let text = Self.everyOptionalValueNull.replacing(entry, with: "")
    try #require(text != Self.everyOptionalValueNull)
    #expect(throws: DecodingError.self) { try Config.decode(Data(text.utf8)) }
  }

  @Test func aDocumentStoredBeforeSharedFoldersHasNone() throws {
    let text = Self.everyKeyAndRawValue.replacing(#","sharedFolders":[{"path":"/work/shared"}]"#, with: "")
    try #require(text != Self.everyKeyAndRawValue)
    let whole = try Config.decode(Data(Self.everyKeyAndRawValue.utf8))
    #expect(try Config.decode(Data(text.utf8)) == whole.replacing(sharedFolders: []))
  }

  @Test(arguments: [true, false])
  func aDocumentStoredBeforeWindowsHasTheirDefaults(hasSharedFolders: Bool) throws {
    let shared = #","sharedFolders":[{"path":"/work/shared"}]"#
    let text = hasSharedFolders ? Self.storedBeforeWindows : Self.storedBeforeWindows.replacing(shared, with: "")
    try #require(text.contains(shared) == hasSharedFolders)
    let whole = try Config.decode(Data(Self.everyKeyAndRawValue.utf8))
    let expected = whole.replacing(
      clients: whole.clients.map { $0.replacing(sites: [], apps: []) },
      sharedFolders: hasSharedFolders ? whole.sharedFolders : [], ignoredSites: [], ignoredApps: [],
      capture: .defaults)
    #expect(try Config.decode(Data(text.utf8)) == expected)
  }

  private static let windowRulesWithoutOptionalValues = document([
    client("client-a").replacing(
      sites: [ConfigSite(site: SitePattern(host: "a.example", port: nil, path: nil), projectID: nil)],
      apps: [ConfigApp(bundleID: "com.example.mail", projectID: nil)])
  ])

  @Test(arguments: [
    #""apps":[{"bundleID":"com.example.mail","projectID":null}]"#,
    #""sites":[{"projectID":null,"site":{"host":"a.example","path":null,"port":null}}]"#,
  ])
  func aWindowRuleHoldsAMissingValueAsNull(entry: String) throws {
    let bytes = Config.encode(Self.windowRulesWithoutOptionalValues)
    #expect(String(decoding: bytes, as: UTF8.self).contains(entry))
    #expect(try Config.decode(bytes) == Self.windowRulesWithoutOptionalValues)
  }

  @Test(arguments: [
    #""bundleID":"com.example.mail","#, #""com.example.mail","projectID":null"#, #""projectID":null,"site""#,
    #","path":null"#, #","port":null"#, #""host":"a.example","#, #""chromeTabs":false,"#, #""excludedApps":[],"#,
    #""excludedSites":[],"#, #","windows":false"#,
  ])
  func everyKeyInsideTheValuesOfWindowsIsRequired(entry: String) throws {
    let kept = [
      #""com.example.mail","projectID":null"#: #""com.example.mail""#, #""projectID":null,"site""#: #""site""#,
    ]
    let whole = String(decoding: Config.encode(Self.windowRulesWithoutOptionalValues), as: UTF8.self)
    let text = whole.replacing(entry, with: kept[entry] ?? "")
    try #require(text != whole)
    #expect(throws: DecodingError.self) { try Config.decode(Data(text.utf8)) }
  }

  @Test(arguments: [
    ("capture", #"{"chromeTabs":false,"excludedApps":[],"excludedSites":[],"windows":false}"#), ("ignoredSites", "[]"),
    ("ignoredApps", "[]"), ("sites", "[]"), ("apps", "[]"),
  ])
  func aValueOfWindowsThatIsNullIsAnError(key: String, value: String) throws {
    let whole = String(decoding: Config.encode(document([client("client-a")])), as: UTF8.self)
    let text = whole.replacing("\"\(key)\":\(value)", with: "\"\(key)\":null")
    try #require(text != whole)
    #expect(throws: DecodingError.self) { try Config.decode(Data(text.utf8)) }
  }

  @Test func aSiteIsNamedByItsHostPortAndPath() {
    #expect(SitePattern(host: "code.example", port: nil, path: nil).text == "code.example")
    #expect(SitePattern(host: "localhost", port: 3000, path: nil).text == "localhost:3000")
    #expect(SitePattern(host: "code.example", port: nil, path: "/client-a").text == "code.example/client-a")
    #expect(SitePattern(host: "code.example", port: 8443, path: "/client-a").text == "code.example:8443/client-a")
  }

  @Test(arguments: [
    #""clients":[],"#, #""ignoredFolders":[],"#,
    #""settings":{"agentRunLimitSeconds":7200,"attendedWaitLimitSeconds":900,"idleAfterSeconds":180,"#
      + #""readingLimitSeconds":600,"readingSecondsPer1000Tokens":180,"roundingMode":"up","roundingStepMinutes":15},"#,
  ])
  func everyOtherKeyOfADocumentIsRequired(entry: String) throws {
    let whole = String(decoding: Config.encode(Config.empty), as: UTF8.self)
    let text = whole.replacing(entry, with: "")
    try #require(text != whole)
    #expect(throws: DecodingError.self) { try Config.decode(Data(text.utf8)) }
  }

  @Test(arguments: ["null", "{}", #""/work""#, #"["/work"]"#, "[{}]", #"[{"path":null}]"#])
  func sharedFoldersThatAreNoEntriesWithAPathAreAnError(value: String) throws {
    let whole = String(decoding: Config.encode(Config.empty), as: UTF8.self)
    let text = whole.replacing(#""sharedFolders":[]"#, with: #""sharedFolders":"# + value)
    try #require(text != whole)
    #expect(throws: DecodingError.self) { try Config.decode(Data(text.utf8)) }
  }

  @Test func aRateThatIsNoNumberIsNeverStored() async {
    await #expect(processExitsWith: .failure) {
      _ = Config.encode(document([client("client-a", terms(amount(.nan)))]))
    }
    await #expect(processExitsWith: .failure) {
      _ = Config.encode(document([client("client-a", terms(amount(100), agentRate: amount(.nan)))]))
    }
  }

  @Test(arguments: ["", "{}", "[]", "{\"clients\":[]}"])
  func whatIsNoDocumentIsAnError(text: String) {
    #expect(throws: DecodingError.self) { try Config.decode(Data(text.utf8)) }
  }
}
