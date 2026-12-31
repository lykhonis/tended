import Foundation
import Testing
import TrackerCore

@Suite struct ObservationLineTests {
  @Test func everyValidLineParsesToItsObservation() throws {
    let results = try SpoolLines.valid().map(ObservationLine.parse)
    try #require(results.count == SampleObservations.all.count)
    for (result, expected) in zip(results, SampleObservations.all) {
      #expect(result == .observation(expected))
    }
  }

  @Test func theValidLinesHoldEveryKind() {
    #expect(Set(SampleObservations.all.map(\.kind)) == Set(ObservationKind.allCases.map(\.rawValue)))
  }

  @Test(arguments: [IngestIssueReason.notJSON, .unsupportedVersion, .unknownKind, .wrongShape, .oversized])
  func everyInvalidFileGivesItsReason(reason: IngestIssueReason) throws {
    #expect(try ObservationLine.parse(SpoolLines.invalid(reason.rawValue)) == .skipped(reason))
  }

  @Test func aDamagedLineIsNotJSONForTheParser() throws {
    #expect(try ObservationLine.parse(SpoolLines.invalid("damaged")) == .skipped(.notJSON))
  }

  @Test func encodedObservationsParseToTheSameValue() throws {
    for observation in SampleObservations.all {
      #expect(try ObservationLine.parse(SpoolLines.encode(observation)) == .observation(observation))
      let decoded = try JSONDecoder().decode(Observation.self, from: JSONEncoder().encode(observation))
      #expect(decoded == observation)
    }
  }

  @Test func sessionSeenNeedsOneFact() {
    #expect(data(of: SpoolLines.line(kind: "session.seen", data: #"{"title":"A"}"#)) == .sessionSeen(.init(title: "A")))
    #expect(
      data(of: SpoolLines.line(kind: "session.seen", data: #"{"directory":"/a","projectID":"p"}"#))
        == .sessionSeen(.init(directory: "/a", projectID: "p")))
    #expect(ObservationLine.parse(SpoolLines.line(kind: "session.seen")) == .skipped(.wrongShape))
    #expect(
      ObservationLine.parse(SpoolLines.line(kind: "session.seen", data: #"{"name":"A"}"#)) == .skipped(.wrongShape))
  }

  @Test func runEndedTakesTheUnknownOutcome() {
    let line = SpoolLines.line(source: #""opencode.import""#, kind: "run.ended", data: #"{"outcome":"unknown"}"#)
    #expect(data(of: line) == .runEnded(outcome: .unknown))
  }

  @Test(arguments: [
    ("focused", TerminalFocus.focused), ("notFocused", .notFocused), ("unknown", .unknown),
  ])
  func viewChangedTakesEachFocus(text: String, focus: TerminalFocus) {
    let line = view(#"{"instanceID":"0a","focus":"\#(text)"}"#)
    #expect(data(of: line) == .viewChanged(instanceID: "0a", focus: focus))
  }

  @Test(arguments: [
    #"{"instanceID":"0a","focus":"blurred"}"#,
    #"{"instanceID":"0a","focus":true}"#,
    #"{"instanceID":"0a","focused":true}"#,
    #"{"instanceID":"0a"}"#,
  ])
  func viewChangedRefusesAnyOtherFocus(json: String) {
    #expect(ObservationLine.parse(view(json)) == .skipped(.wrongShape))
  }

  @Test(arguments: [
    ("writeFailed", DropReason.writeFailed), ("sizeLimit", .sizeLimit), ("oversized", .oversized),
    ("unexpectedEvent", .unexpectedEvent), ("callFailed", .callFailed),
  ])
  func spoolDroppedTakesEachReason(text: String, reason: DropReason) {
    let line = SpoolLines.line(kind: "spool.dropped", sessionID: nil, data: #"{"count":7,"reason":"\#(text)"}"#)
    #expect(data(of: line) == .spoolDropped(count: 7, reason: reason))
  }

  @Test(arguments: [
    #"{"count":1,"reason":"other"}"#, #"{"count":-1,"reason":"writeFailed"}"#, #"{"reason":"writeFailed"}"#,
    #"{"count":1.5,"reason":"writeFailed"}"#, #"{"count":true,"reason":"writeFailed"}"#,
  ])
  func spoolDroppedRefusesAnotherReasonOrCount(json: String) {
    #expect(
      ObservationLine.parse(SpoolLines.line(kind: "spool.dropped", sessionID: nil, data: json))
        == .skipped(.wrongShape))
  }

  @Test(arguments: [
    ("spool.opened", ObservationData.spoolOpened), ("spool.closed", .spoolClosed),
  ])
  func spoolOpenedAndClosedParse(kind: String, expected: ObservationData) {
    #expect(data(of: SpoolLines.line(kind: kind, sessionID: nil)) == expected)
  }

  @Test func theLimitIs64KBWithoutTheNewline() throws {
    let empty = SpoolLines.line(kind: "session.seen", data: #"{"title":""}"#).count
    let fitting = String(repeating: "x", count: 65_536 - empty)
    let line = SpoolLines.line(kind: "session.seen", data: #"{"title":"\#(fitting)"}"#)
    try #require(line.count == 65_536)
    #expect(data(of: line) == .sessionSeen(.init(title: fitting)))
    let longer = SpoolLines.line(kind: "session.seen", data: #"{"title":"\#(fitting)x"}"#)
    #expect(ObservationLine.parse(longer) == .skipped(.oversized))
  }

  @Test(arguments: [
    SpoolLines.line(id: "1", kind: "run.started"),
    SpoolLines.line(id: "null", kind: "run.started"),
    SpoolLines.line(source: #""elsewhere""#, kind: "run.started"),
    SpoolLines.line(source: #""presence""#, kind: "run.started"),
    SpoolLines.line(source: #""opencode.server""#, kind: "pin.ended", sessionID: nil),
    SpoolLines.line(kind: "run.started", at: "1.5"),
    SpoolLines.line(kind: "run.started", at: #""1768467600000""#),
    SpoolLines.line(kind: "run.started", at: "9223372036854775808"),
    SpoolLines.line(kind: "run.started", sessionID: nil),
    SpoolLines.line(kind: "run.started", sessionID: "null"),
    SpoolLines.line(kind: "run.started", sessionID: "7"),
    SpoolLines.line(source: #""opencode.tui""#, kind: "view.closed", sessionID: "null", data: #"{"instanceID":"0a"}"#),
    SpoolLines.line(kind: "run.started", data: "[]"),
    SpoolLines.line(kind: "run.started", data: "null"),
    SpoolLines.line(kind: "session.seen", data: #"{"directory":"/a","title":null}"#),
    SpoolLines.line(kind: "session.seen", data: #"{"directory":"/a","createdAt":"1"}"#),
    SpoolLines.line(kind: "prompt.sent", data: #"{"messageID":"m"}"#),
    SpoolLines.line(kind: "prompt.sent", data: #"{"messageID":"m","automation":0}"#),
    SpoolLines.line(kind: "owner.asked", data: #"{"requestID":"r","type":"question"}"#),
    SpoolLines.line(v: #""1""#, kind: "run.started"),
    Data(#"{"id":"id-1","kind":"run.started"}"#.utf8),
    Data(#"{"v":1,"id":"id-1"}"#.utf8),
    Data(#"{"v":1,"kind":7}"#.utf8),
    Data("[]".utf8),
    Data("1".utf8),
  ])
  func aLineOfAnotherShapeIsWrongShape(line: Data) {
    #expect(ObservationLine.parse(line) == .skipped(.wrongShape), "\(String(decoding: line, as: UTF8.self))")
  }

  @Test func numbersAtTheirLimitsParse() throws {
    let atLimits =
      [0, 253_402_300_799_999].flatMap(SampleObservations.withEachTime)
      + [0, 1_000_000_000].flatMap(SampleObservations.withEachCount)
    for observation in atLimits {
      #expect(try ObservationLine.parse(SpoolLines.encode(observation)) == .observation(observation))
    }
  }

  @Test func numbersPastTheirLimitsAreWrongShape() throws {
    let pastLimits =
      [-1, 253_402_300_800_000, .min, .max].flatMap(SampleObservations.withEachTime)
      + [-1, 1_000_000_001, .min, .max].flatMap(SampleObservations.withEachCount)
    for observation in pastLimits {
      #expect(try ObservationLine.parse(SpoolLines.encode(observation)) == .skipped(.wrongShape), "\(observation)")
    }
  }

  @Test func aVersionWrittenAsAWholeDecimalIsThatVersion() {
    #expect(data(of: SpoolLines.line(v: "1.0", kind: "run.started")) == .runStarted)
    #expect(ObservationLine.parse(SpoolLines.line(v: "2.0", kind: "run.started")) == .skipped(.unsupportedVersion))
  }

  @Test func theVersionIsJudgedBeforeTheKindAndTheKindBeforeTheShape() {
    #expect(ObservationLine.parse(Data(#"{"v":2,"kind":"run.paused"}"#.utf8)) == .skipped(.unsupportedVersion))
    #expect(ObservationLine.parse(Data(#"{"v":1,"kind":"run.paused"}"#.utf8)) == .skipped(.unknownKind))
  }

  @Test(arguments: ["pause.started", "pause.ended"])
  func aPauseIsNoKind(name: String) {
    let line = SpoolLines.line(source: #""manual""#, kind: name, sessionID: nil)
    #expect(ObservationLine.parse(line) == .skipped(.unknownKind))
    #expect(ObservationKind(rawValue: name) == nil)
  }

  @Test(arguments: [
    Data(),
    Data("   ".utf8),
    Data(repeating: UInt8(ascii: "["), count: 65_536),
    SpoolLines.line(kind: "run.started") + Data("{}".utf8),
    SpoolLines.line(kind: "run.started", data: #"{"extra":"\ud83d"}"#),
    SpoolLines.line(kind: "run.started", data: #"{"extra":1-2}"#),
    SpoolLines.line(kind: "run.started", data: #"{"extra":""#) + Data([0xFF]) + Data(#""}}"#.utf8),
    Data(SpoolLines.line(kind: "run.started").flatMap { [$0, 0] }),
  ])
  func textThatIsNotJSONInUTF8IsNotJSON(line: Data) {
    #expect(ObservationLine.parse(line) == .skipped(.notJSON))
  }

  @Test func aLineOfAWebAppParsesToItself() throws {
    let line = window(
      #"{"state":"shown","app":"com.example.browser.app.abc","webApp":{"parent":"com.example.browser","host":"a.example"}}"#
    )
    let front = WindowFront.shown(
      ShownWindow(
        app: "com.example.browser.app.abc", appName: nil, title: nil, document: nil, documentKind: nil, address: nil,
        webApp: WebAppOrigin(parent: "com.example.browser", host: "a.example")))
    #expect(data(of: line) == .windowFront(front))
    let observation = Observation(id: "id-1", source: .window, at: 1, sessionID: nil, data: .windowFront(front))
    #expect(try ObservationLine.parse(SpoolLines.encode(observation)) == .observation(observation))
  }

  @Test(arguments: [
    "{}", #"{"state":"hidden"}"#, #"{"state":"shown"}"#, #"{"state":"shown","title":"A"}"#,
    #"{"state":"shown","app":""}"#, #"{"state":"shown","app":"a","document":"a.txt"}"#,
    #"{"state":"shown","app":"a","webApp":{"host":"a.example"}}"#,
    #"{"state":"shown","app":"a","webApp":{"parent":"b"}}"#,
  ])
  func aWindowWithoutWhatItsStateNeedsIsWrongShape(json: String) {
    #expect(ObservationLine.parse(window(json)) == .skipped(.wrongShape))
  }

  @Test(
    arguments: ["withheld", "none"],
    [
      #""app":"a""#, #""appName":"A""#, #""title":"A""#, #""document":"/a""#, #""documentKind":"file""#,
      #""address":{"scheme":"https"}"#, #""webApp":{"parent":"b","host":"a.example"}"#, #""app":null"#, #""other":1"#,
    ])
  func aStateThatShowsNothingCarriesNoOtherField(state: String, field: String) {
    #expect(data(of: window(#"{"state":"\#(state)"}"#)) != nil)
    #expect(ObservationLine.parse(window(#"{"state":"\#(state)",\#(field)}"#)) == .skipped(.wrongShape))
  }

  @Test(arguments: [
    #""appName":null"#, #""title":null"#, #""document":null"#, #""documentKind":null"#, #""address":null"#,
    #""webApp":null"#, #""address":{"scheme":"https","host":null}"#, #""address":{"scheme":"https","port":null}"#,
    #""address":{"scheme":"https","path":null}"#,
  ])
  func aFieldOfAWindowIsLeftOutAndNeverNull(field: String) {
    #expect(ObservationLine.parse(window(#"{"state":"shown","app":"a",\#(field)}"#)) == .skipped(.wrongShape))
  }

  @Test func aWindowWithASessionIsWrongShape() {
    let line = SpoolLines.line(source: #""window""#, kind: "window.front", data: #"{"state":"none"}"#)
    #expect(ObservationLine.parse(line) == .skipped(.wrongShape))
  }

  private func window(_ json: String) -> Data {
    SpoolLines.line(source: #""window""#, kind: "window.front", sessionID: nil, data: json)
  }

  private func view(_ json: String) -> Data {
    SpoolLines.line(source: #""opencode.tui""#, kind: "view.changed", data: json)
  }

  private func data(of line: Data) -> ObservationData? {
    guard case .observation(let observation) = ObservationLine.parse(line) else { return nil }
    return observation.data
  }
}
