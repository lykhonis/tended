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
    #"{"clients":[{"archived":false,"folders":[{"path":"/work/a","projectID":null}],"id":"client-a","#
    + #""name":"Client A","projects":[],"#
    + #""terms":{"agentBilled":true,"agentGrouping":"separate","agentRate":null,"#
    + #""attendedWaitBilled":true,"attendedWaitLimitSeconds":null,"rate":null,"#
    + #""roundingMode":null,"roundingStepMinutes":null}}],"ignoredFolders":[],"#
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
          folders: [ConfigFolder(path: "/work/a", projectID: "website")]),
        client("client-b", name: "Client B", terms(roundingMode: .up)),
      ],
      ignoredFolders: ["/play"], sharedFolders: [ConfigSharedFolder(path: "/work/shared")])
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
