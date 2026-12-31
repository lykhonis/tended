import Testing
import TrackerCore

@Suite struct ObservationRulesTests {
  @Test func onlyWhatTheOwnerOrAnAgentDoesMeansActivity() {
    #expect(
      Set(ObservationKind.allCases.filter(\.meansActivity)) == [
        .promptSent, .runStarted, .runAlive, .runEnded, .responseFinished, .ownerAsked, .ownerAnswered, .resultViewed,
        .viewAlive, .inputMinute,
      ])
  }

  @Test func everySamplePasses() {
    for sample in SampleObservations.all {
      #expect(throws: Never.self, "\(sample.id)") { try sample.validate() }
    }
  }

  @Test func aSessionSeenNeedsAFact() {
    let observation = Observation(
      id: "id-1", source: .server, at: 1, sessionID: "ses_sample", data: .sessionSeen(SessionFacts()))
    #expect(throws: ObservationProblem.noSessionFact) { try observation.validate() }
  }

  @Test func aKindComesOnlyFromItsSources() {
    let observation = Observation(id: "id-1", source: .manual, at: 1, sessionID: "ses_sample", data: .runStarted)
    #expect(throws: ObservationProblem.sourceDoesNotGiveKind) { try observation.validate() }
  }

  @Test func aKindThatConcernsASessionNeedsOne() {
    let observation = Observation(id: "id-1", source: .server, at: 1, sessionID: nil, data: .runStarted)
    #expect(throws: ObservationProblem.missingSession) { try observation.validate() }
  }

  @Test(arguments: [0, 253_402_300_799_999] as [Int64])
  func aTimeAtALimitPasses(time: Int64) {
    for observation in SampleObservations.withEachTime(time) {
      #expect(throws: Never.self, "\(observation.kind)") { try observation.validate() }
    }
  }

  @Test(arguments: [-1, 253_402_300_800_000, .min, .max] as [Int64])
  func aTimePastALimitFails(time: Int64) {
    for observation in SampleObservations.withEachTime(time) {
      #expect(throws: ObservationProblem.timeOutOfRange, "\(observation.kind)") { try observation.validate() }
    }
  }

  @Test(arguments: [0, 1_000_000_000])
  func aCountAtALimitPasses(count: Int) {
    for observation in SampleObservations.withEachCount(count) {
      #expect(throws: Never.self, "\(observation.kind)") { try observation.validate() }
    }
  }

  @Test(arguments: [-1, 1_000_000_001, .min, .max])
  func aCountPastALimitFails(count: Int) {
    for observation in SampleObservations.withEachCount(count) {
      #expect(throws: ObservationProblem.countOutOfRange, "\(observation.kind)") { try observation.validate() }
    }
  }

  @Test func onlyTheWindowSourceGivesAWindow() {
    for source in ObservationSource.allCases where source != .window {
      let observation = Observation(id: "id-1", source: source, at: 1, sessionID: nil, data: .windowFront(.none))
      #expect(throws: ObservationProblem.sourceDoesNotGiveKind, "\(source)") { try observation.validate() }
    }
  }

  @Test(arguments: [WindowFront.withheld, .none, .shown(window())])
  func aWindowConcernsNoSession(front: WindowFront) {
    let observation = Observation(
      id: "id-1", source: .window, at: 1, sessionID: "ses_sample", data: .windowFront(front))
    #expect(throws: ObservationProblem.unexpectedSession) { try observation.validate() }
  }

  @Test(arguments: [
    window(app: text(255), appName: text(255), title: text(300)),
    window(app: text(255, of: "👩‍👩‍👧"), title: text(300, of: "👩‍👩‍👧")),
    window(document: "/" + text(1023), documentKind: .file),
    window(document: "/a"),
    window(address: address(host: text(253), port: 1, path: text(1024))),
    window(address: address(port: 65_535)),
    window(address: address(host: nil)), window(address: address(scheme: text(64))),
    window(webApp: WebAppOrigin(parent: text(255), host: text(253))),
  ])
  func aWindowAtItsLimitsPasses(window: ShownWindow) {
    #expect(throws: Never.self) { try observation(window).validate() }
  }

  @Test(arguments: [
    window(app: ""), window(app: text(256)), window(appName: text(256)), window(title: text(301)),
    window(document: ""), window(document: "a.txt"), window(document: "/" + text(1024)),
    window(documentKind: .file),
    window(address: address(scheme: "")), window(address: address(scheme: text(65))),
    window(address: address(host: "")), window(address: address(path: "/a?b")),
    window(address: address(path: "/a#b")),
    window(address: address(host: text(254))), window(address: address(path: text(1025))),
    window(address: address(port: 0)), window(address: address(port: -1)), window(address: address(port: 65_536)),
    window(webApp: WebAppOrigin(parent: "", host: "a.example")),
    window(webApp: WebAppOrigin(parent: "b", host: "")),
    window(webApp: WebAppOrigin(parent: text(256), host: "a.example")),
    window(webApp: WebAppOrigin(parent: "b", host: text(254))),
    window(title: "A", webApp: webApp), window(document: "/a", webApp: webApp),
    window(address: address(), webApp: webApp),
  ])
  func aWindowPastItsLimitsFails(window: ShownWindow) {
    #expect(throws: ObservationProblem.windowOutOfRange) { try observation(window).validate() }
  }

  private static let webApp = WebAppOrigin(parent: "b", host: "a.example")

  private static func text(_ count: Int, of character: Character = "a") -> String {
    String(repeating: character, count: count)
  }

  private static func address(
    scheme: String = "https", host: String? = "a.example", port: Int? = nil, path: String? = nil
  ) -> WebAddress {
    WebAddress(scheme: scheme, host: host, port: port, path: path)
  }

  private static func window(
    app: String = "a", appName: String? = nil, title: String? = nil, document: String? = nil,
    documentKind: DocumentKind? = nil, address: WebAddress? = nil, webApp: WebAppOrigin? = nil
  ) -> ShownWindow {
    ShownWindow(
      app: app, appName: appName, title: title, document: document, documentKind: documentKind, address: address,
      webApp: webApp)
  }

  private func observation(_ window: ShownWindow) -> Observation {
    Observation(id: "id-1", source: .window, at: 1, sessionID: nil, data: .windowFront(.shown(window)))
  }
}
