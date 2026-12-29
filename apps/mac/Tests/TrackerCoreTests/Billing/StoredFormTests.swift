import Foundation
import Testing
import TrackerCore

/// Saved reports are never rewritten, so these bytes must stay readable and must stay what is written.
@Suite struct StoredFormTests {
  /// With every category, basis and kind, and numbers that a floating-point number does not hold.
  private static let line =
    #"{"agentAmount":{"amount":98765432109876543.21,"currency":"EUR"},"agentHours":0.0833333333,"agentSeconds":300,"#
    + #""attendedWaitSeconds":60,"attentionAmount":{"amount":12.35,"currency":"EUR"},"attentionHours":0.25,"#
    + #""attentionSeconds":660,"clientID":"client-a","day":"2026-01-05","estimatedAgentSeconds":300,"#
    + #""estimatedAttentionSeconds":0,"projectID":"website","rows":["#
    + #"{"amount":{"amount":12.35,"currency":"EUR"},"hours":0.25,"kind":"attention","#
    + #""rate":{"currency":"EUR","perHour":49.4001}},"#
    + #"{"amount":{"amount":98765432109876543.21,"currency":"EUR"},"hours":0.0833333333,"kind":"agent","#
    + #""rate":{"currency":"EUR","perHour":0.3}},"#
    + #"{"amount":null,"hours":0.3333333333,"kind":"merged","rate":null}],"segments":["#
    + #"{"basis":"observed","category":"attention","clientID":"client-a","evidence":["input-1","view-1"],"#
    + #""projectShares":[{"projectID":"website","sessionIDs":["ses-a"],"share":1}],"#
    + #""range":{"end":1767604200000,"start":1767603600000}},"#
    + #"{"basis":"observed","category":"attendedWait","clientID":"client-a","evidence":["input-1"],"#
    + #""projectShares":[{"projectID":"website","sessionIDs":["ses-a"],"share":1}],"#
    + #""range":{"end":1767604260000,"start":1767604200000}},"#
    + #"{"basis":"estimated","category":"agent","clientID":"client-a","evidence":["run-1"],"projectShares":["#
    + #"{"projectID":null,"sessionIDs":[],"share":0.33333333333333333333333333333333333333},"#
    + #"{"projectID":"website","sessionIDs":["ses-a","ses-b"],"share":0.66666666666666666666666666666666666667}],"#
    + #""range":{"end":1767604560000,"start":1767604260000}}],"sessionTitles":["Price list","Login"]}"#

  private static let lineWithoutOptionalValues =
    #"{"agentAmount":null,"agentHours":0,"agentSeconds":0,"attendedWaitSeconds":0,"attentionAmount":null,"#
    + #""attentionHours":1,"attentionSeconds":3600,"clientID":"client-a","day":"2026-01-05","#
    + #""estimatedAgentSeconds":0,"estimatedAttentionSeconds":0,"projectID":null,"rows":[],"segments":[],"#
    + #""sessionTitles":[]}"#

  private static let total =
    #"{"agentHours":0.0833333333,"amounts":[{"amount":98765432109876543.21,"currency":"EUR"},"#
    + #"{"amount":3,"currency":"JPY"}],"attentionHours":0.25,"clientID":"client-a","estimatedAgentSeconds":300,"#
    + #""estimatedAttentionSeconds":60,"rows":["#
    + #"{"amounts":[{"amount":12.35,"currency":"EUR"}],"hours":0.25,"kind":"attention"},"#
    + #"{"amounts":[],"hours":0.0833333333,"kind":"agent"}]}"#

  private func segment(
    _ start: Moment, _ end: Moment, _ category: ClockCategory, _ shares: [ProjectShare], _ basis: Basis,
    _ evidence: [String]
  ) -> ClockSegment {
    ClockSegment(
      range: TimeRange(start: start.milliseconds, end: end.milliseconds), clientID: "client-a", category: category,
      projectShares: shares, basis: basis, evidence: evidence)
  }

  private var expectedLine: ReportLine {
    let whole = [ProjectShare(projectID: "website", share: 1, sessionIDs: ["ses-a"])]
    let third = decimal("0.33333333333333333333333333333333333333")
    let split = [
      ProjectShare(projectID: nil, share: third, sessionIDs: []),
      ProjectShare(projectID: "website", share: 1 - third, sessionIDs: ["ses-a", "ses-b"]),
    ]
    return ReportLine(
      day: "2026-01-05", clientID: "client-a", projectID: "website", attentionSeconds: 660, attendedWaitSeconds: 60,
      agentSeconds: 300, estimatedAttentionSeconds: 0, estimatedAgentSeconds: 300, attentionHours: decimal("0.25"),
      agentHours: decimal("0.0833333333"), attentionAmount: money("12.35"),
      agentAmount: money("98765432109876543.21"),
      rows: [
        ReportRow(kind: .attention, hours: decimal("0.25"), rate: rate("49.4001"), amount: money("12.35")),
        ReportRow(
          kind: .agent, hours: decimal("0.0833333333"), rate: rate("0.3"), amount: money("98765432109876543.21")),
        ReportRow(kind: .merged, hours: decimal("0.3333333333"), rate: nil, amount: nil),
      ],
      sessionTitles: ["Price list", "Login"],
      segments: [
        segment("09:00", "09:10", .attention, whole, .observed, ["input-1", "view-1"]),
        segment("09:10", "09:11", .attendedWait, whole, .observed, ["input-1"]),
        segment("09:11", "09:16", .agent, split, .estimated, ["run-1"]),
      ])
  }

  private func text<Value: Encodable>(_ value: Value) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return String(decoding: try encoder.encode(value), as: UTF8.self)
  }

  private func read<Value: Decodable>(_ type: Value.Type, _ text: String) throws -> Value {
    try JSONDecoder().decode(type, from: Data(text.utf8))
  }

  @Test func aStoredLineIsReadAndWrittenExactly() throws {
    #expect(try text(expectedLine) == Self.line)
    #expect(try read(ReportLine.self, Self.line) == expectedLine)
  }

  @Test func aStoredLineHoldsMissingValuesAsNull() throws {
    let expected = ReportLine(
      day: "2026-01-05", clientID: "client-a", projectID: nil, attentionSeconds: 3600, attendedWaitSeconds: 0,
      agentSeconds: 0, estimatedAttentionSeconds: 0, estimatedAgentSeconds: 0, attentionHours: 1, agentHours: 0,
      attentionAmount: nil, agentAmount: nil, rows: [], sessionTitles: [], segments: [])
    #expect(try text(expected) == Self.lineWithoutOptionalValues)
    #expect(try read(ReportLine.self, Self.lineWithoutOptionalValues) == expected)
  }

  @Test func aStoredTotalIsReadAndWrittenExactly() throws {
    let expected = ClientTotal(
      clientID: "client-a", attentionHours: decimal("0.25"), agentHours: decimal("0.0833333333"),
      estimatedAttentionSeconds: 60, estimatedAgentSeconds: 300,
      rows: [
        TotalRow(kind: .attention, hours: decimal("0.25"), amounts: [money("12.35")]),
        TotalRow(kind: .agent, hours: decimal("0.0833333333"), amounts: []),
      ],
      amounts: [money("98765432109876543.21"), money("3", "JPY")])
    #expect(try text(expected) == Self.total)
    #expect(try read(ClientTotal.self, Self.total) == expected)
  }

  /// The stored text with one key after the other renamed, at every depth.
  private static func withOneKeyMissing(_ text: String) -> [String] {
    text.matches(of: /"\w+":/).map { text.replacingCharacters(in: $0.range, with: #""gone":"#) }
  }

  @Test(arguments: withOneKeyMissing(line) + withOneKeyMissing(lineWithoutOptionalValues))
  func aMissingKeyOfALineIsAnError(text: String) {
    #expect(throws: DecodingError.self) { try read(ReportLine.self, text) }
  }

  @Test(arguments: withOneKeyMissing(total))
  func aMissingKeyOfATotalIsAnError(text: String) {
    #expect(throws: DecodingError.self) { try read(ClientTotal.self, text) }
  }
}
