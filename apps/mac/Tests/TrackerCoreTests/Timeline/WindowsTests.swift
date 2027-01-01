import Foundation
import Testing
import TrackerCore

private enum Sample {
  static let bank = "bank.example"
  static let browser = "com.example.browser"
  static let passwords = "com.apple.Passwords"

  static func app(_ app: String) -> WindowFront {
    .shown(
      ShownWindow(app: app, appName: nil, title: "Title", document: nil, documentKind: nil, address: nil, webApp: nil))
  }

  static func page(_ host: String, in app: String = browser) -> WindowFront {
    let address = WebAddress.stored(from: "https://\(host)/account")
    return .shown(
      ShownWindow(
        app: app, appName: nil, title: "Title", document: nil, documentKind: nil, address: address, webApp: nil))
  }

  static func webApp(parent: String = browser, host: String = bank) -> WindowFront {
    .shown(
      ShownWindow(
        app: "\(parent).app.abcdef", appName: "Bank", title: nil, document: nil, documentKind: nil, address: nil,
        webApp: WebAppOrigin(parent: parent, host: host)))
  }

  static func settings(apps: [String] = [], sites: [String] = []) -> CaptureSettings {
    CaptureSettings(windows: true, chromeTabs: true, excludedApps: apps, excludedSites: sites)
  }
}

private protocol WindowDays {}

extension WindowDays {
  var clientA: Target { Target.client(clientID: "client-a", projectID: nil) }
  var clientB: Target { Target.client(clientID: "client-b", projectID: nil) }

  fileprivate func document(
    capture: CaptureSettings = .defaults, apps: [String: String] = [:]
  ) -> ConfigDocument {
    let clients = ["client-a", "client-b"].map { id in
      ConfigClient(
        id: id, name: id, archived: false, terms: .defaults, projects: [], folders: [], sites: [],
        apps: apps.filter { $0.value == id }.keys.sorted().map { ConfigApp(bundleID: $0, projectID: nil) })
    }
    return ConfigDocument(
      settings: .defaults, clients: clients, ignoredFolders: [], sharedFolders: [], ignoredSites: [], ignoredApps: [],
      capture: capture)
  }

  fileprivate func version(
    _ number: Int, _ document: ConfigDocument, from day: LocalDay = "2026-01-01", undone: Bool = false
  ) -> ConfigVersion {
    ConfigVersion(
      version: number, document: document, origin: .file, acceptedAt: 1, appliesFrom: day, undone: undone)
  }

  fileprivate func builder(_ versions: ConfigVersion...) -> DayBuilder {
    var builder = DayBuilder()
    builder.config = ConfigHistory(versions: versions)
    builder.appRuns = [DayBuilder.run(from: "08:00", stopped: "12:00")]
    return builder
  }

  fileprivate func range(_ start: Moment, _ end: Moment) -> TimeRange {
    TimeRange(start: start.milliseconds, end: end.milliseconds)
  }
}

@Suite struct WhatMayBeShownTests: WindowDays {
  @Test(arguments: [
    (settings: Sample.settings(apps: ["com.example.chat"]), front: Sample.app("com.example.chat")),
    (settings: Sample.settings(apps: ["COM.EXAMPLE.CHAT"]), front: Sample.app("com.example.chat")),
    (settings: Sample.settings(sites: [Sample.bank]), front: Sample.page(Sample.bank)),
    (settings: Sample.settings(sites: [Sample.bank]), front: Sample.page("www.\(Sample.bank)")),
    (settings: Sample.settings(), front: Sample.app(Sample.passwords)),
    (settings: Sample.settings(), front: Sample.app("com.apple.keychainaccess")),
  ])
  func anExcludedWindowIsWithheld(settings: CaptureSettings, front: WindowFront) {
    #expect(front.displayed(under: settings) == .withheld)
  }

  @Test(arguments: [
    (settings: Sample.settings(apps: ["com.example.chat"]), front: Sample.app("com.example.editor")),
    (settings: Sample.settings(sites: [Sample.bank]), front: Sample.page("other.example")),
    (settings: Sample.settings(sites: ["www.\(Sample.bank)"]), front: Sample.page(Sample.bank)),
    (settings: Sample.settings(apps: [Sample.browser]), front: Sample.page(Sample.bank, in: "com.example.other")),
    (settings: CaptureSettings.defaults, front: Sample.app("com.example.editor")),
    (settings: Sample.settings(apps: ["com.example.chat"]), front: WindowFront.withheld),
    (settings: Sample.settings(apps: ["com.example.chat"]), front: WindowFront.none),
  ])
  func anyOtherWindowIsAsItIs(settings: CaptureSettings, front: WindowFront) {
    #expect(front.displayed(under: settings) == front)
  }

  @Test(arguments: [
    Sample.settings(apps: [Sample.browser]), Sample.settings(apps: ["\(Sample.browser).app.abcdef"]),
    Sample.settings(sites: [Sample.bank]),
    Sample.settings(sites: ["example"]),
  ])
  func aWebAppIsWithheldWhenItsParentOrItsSiteIsExcluded(settings: CaptureSettings) {
    #expect(Sample.webApp().displayed(under: settings) == .withheld)
  }

  @Test func aWebAppOfAParentThatIsAlwaysExcludedIsWithheld() {
    #expect(Sample.webApp(parent: Sample.passwords).displayed(under: Sample.settings()) == .withheld)
  }

  @Test(arguments: [Sample.settings(sites: ["other.example"]), Sample.settings(apps: ["com.example.other"])])
  func aWebAppOfAnotherSiteAndAnotherBrowserIsAsItIs(settings: CaptureSettings) {
    #expect(Sample.webApp().displayed(under: settings) == Sample.webApp())
  }
}

@Suite struct ShownOfAStretchTests: WindowDays {
  @Test func aStretchOfAnExcludedWindowHasItWithheldAndStoredAsItIs() {
    var builder = builder(version(1, document(capture: Sample.settings(apps: ["com.example.chat"]))))
    builder.front(Sample.app("com.example.chat"), at: "09:00")
    let stretch = builder.windows().first
    #expect(stretch?.shown == .withheld)
    #expect(stretch?.window == Sample.app("com.example.chat"))
  }

  @Test func withTheVersionUndoneTheWindowIsShown() {
    var builder = builder(
      version(1, document()), version(2, document(capture: Sample.settings(apps: ["com.example.chat"])), undone: true))
    builder.front(Sample.app("com.example.chat"), at: "09:00")
    #expect(builder.windows().first?.shown == Sample.app("com.example.chat"))
  }

  @Test(arguments: [WindowFront.withheld, WindowFront.none])
  func aStretchThatShowsNothingIsTheSameInBoth(front: WindowFront) {
    var builder = builder(version(1, document(capture: Sample.settings(apps: ["com.example.chat"]))))
    builder.front(front, at: "09:00")
    let stretch = builder.windows().first
    #expect(stretch?.window == front)
    #expect(stretch?.shown == front)
  }

  @Test(arguments: [
    Sample.settings(sites: [Sample.bank]), Sample.settings(apps: [Sample.browser]),
  ])
  func aLaterVersionHidesAWebAppOfEarlierDays(settings: CaptureSettings) {
    var builder = builder(
      version(1, document()), version(2, document(capture: settings), from: "2026-01-07"))
    builder.appRuns = [DayBuilder.run(from: "01-05 08:00", stopped: "01-07 12:00")]
    builder.front(Sample.webApp(), at: "01-05 09:00")
    builder.front(Sample.webApp(), at: "01-06 09:00")
    builder.front(Sample.webApp(), at: "01-07 09:00")
    let result = builder.result(from: "01-05 00:00", until: "01-08 00:00", now: "01-07 12:00")
    #expect(result.windows.count == 5)
    #expect(result.windows.allSatisfy { $0.shown == .withheld })
    #expect(result.windows.allSatisfy { $0.window == Sample.webApp() })
  }

  @Test func aResultWithStretchesIsEqualAfterEncodingAndDecoding() throws {
    var builder = builder(
      version(1, document(capture: Sample.settings(sites: [Sample.bank]), apps: ["com.example.editor": "client-a"])))
    builder.front(Sample.app("com.example.editor"), at: "09:00")
    builder.front(Sample.page(Sample.bank), at: "10:00")
    builder.front(.withheld, at: "10:30")
    builder.front(.none, at: "11:00")
    let result = builder.result(from: "08:00", until: "12:00", now: "12:00")
    #expect(result.windows.count == 4)
    let decoded = try JSONDecoder().decode(CalculationResult.self, from: JSONEncoder().encode(result))
    #expect(decoded == result)
  }
}

@Suite struct WhatWasInFrontTests: WindowDays {
  @Test func aRowHoldsUntilTheNextOne() {
    var builder = builder(version(1, document()))
    builder.front(Sample.app("com.example.editor"), at: "09:00", id: "front-1")
    builder.front(Sample.app("com.example.chat"), at: "10:00", id: "front-2")
    let stretches = builder.windows()
    #expect(stretches.map(\.range) == [range("09:00", "10:00"), range("10:00", "12:00")])
    #expect(stretches.map(\.observationID) == ["front-1", "front-2"])
    #expect(stretches.map(\.window) == [Sample.app("com.example.editor"), Sample.app("com.example.chat")])
  }

  @Test func theLastRowEndsWithItsRunningTime() {
    var builder = builder(version(1, document()))
    builder.front(Sample.app("com.example.editor"), at: "11:00")
    #expect(builder.windows().map(\.range) == [range("11:00", "12:00")])
  }

  @Test func ofTwoRunningTimesThatOverlapTheFirstToEndEndsIt() {
    var builder = builder(version(1, document()))
    builder.appRuns = [
      DayBuilder.run(from: "08:00", stopped: "10:00"), DayBuilder.run(from: "09:00", stopped: "12:00"),
    ]
    builder.front(Sample.app("com.example.editor"), at: "09:30")
    #expect(builder.windows().map(\.range) == [range("09:30", "10:00")])
  }

  @Test func noneEndsWhatWasInFront() {
    var builder = builder(version(1, document()))
    builder.front(Sample.app("com.example.editor"), at: "09:00")
    builder.front(.none, at: "10:00")
    builder.front(Sample.app("com.example.chat"), at: "11:00")
    let stretches = builder.windows()
    #expect(stretches.map(\.range) == [range("09:00", "10:00"), range("10:00", "11:00"), range("11:00", "12:00")])
    #expect(stretches.map(\.window) == [Sample.app("com.example.editor"), .none, Sample.app("com.example.chat")])
  }

  @Test func aRowBeforeAnyRunningTimeGivesNothing() {
    var builder = builder(version(1, document()))
    builder.front(Sample.app("com.example.editor"), at: "07:00")
    builder.front(Sample.app("com.example.editor"), at: "12:30")
    #expect(builder.windows().isEmpty)
  }

  @Test func ofTwoRowsInOneMomentTheLaterIdentifierIsInFront() {
    var builder = builder(version(1, document()))
    builder.front(Sample.app("com.example.editor"), at: "09:00", id: "front-1")
    builder.front(Sample.app("com.example.chat"), at: "09:00", id: "front-2")
    #expect(builder.windows().map(\.observationID) == ["front-2"])
  }

  @Test func aRowAfterNowIsNotInFront() {
    var builder = builder(version(1, document()))
    builder.front(Sample.app("com.example.editor"), at: "09:00")
    builder.front(Sample.app("com.example.chat"), at: "11:00")
    #expect(builder.windows(now: "10:00").map(\.range) == [range("09:00", "10:00")])
  }

  @Test func theRangeCutsTheStretches() {
    var builder = builder(version(1, document()))
    builder.front(Sample.app("com.example.editor"), at: "09:00")
    builder.front(Sample.app("com.example.chat"), at: "10:00")
    #expect(
      builder.windows(from: "09:30", until: "10:30").map(\.range) == [range("09:30", "10:00"), range("10:00", "10:30")])
    #expect(builder.windows(from: "12:00", until: "13:00").isEmpty)
  }

  @Test func aStretchIsCutAtMidnightAndDecidedByTheRulesOfEachDay() {
    let first = document(apps: ["com.example.editor": "client-a"])
    let second = document(apps: ["com.example.editor": "client-b"])
    var builder = builder(version(1, first, from: "2026-01-05"), version(2, second, from: "2026-01-06"))
    builder.appRuns = [DayBuilder.run(from: "01-05 08:00", stopped: "01-06 12:00")]
    builder.front(Sample.app("com.example.editor"), at: "01-05 22:00")
    let stretches = builder.windows(from: "01-05 00:00", until: "01-07 00:00", now: "01-07 00:00")
    #expect(stretches.map(\.range) == [range("01-05 22:00", "01-06 00:00"), range("01-06 00:00", "01-06 12:00")])
    #expect(stretches.map(\.decision.target) == [clientA, clientB])
    #expect(Set(stretches.map(\.observationID)).count == 1)
  }

  @Test func theResultHoldsTheStretchesOfItsRangeOnly() {
    var builder = builder(version(1, document()))
    builder.front(Sample.app("com.example.editor"), at: "09:00")
    builder.front(Sample.app("com.example.chat"), at: "10:00")
    let result = builder.result(from: "09:30", until: "10:30", now: "12:00")
    #expect(result.windows.map(\.range) == [range("09:30", "10:00"), range("10:00", "10:30")])
  }
}
