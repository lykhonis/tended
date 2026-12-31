import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct WindowPropertyTests {
  private static let apps = [
    "com.example.editor", "com.example.browser", "com.example.browser.app.abc", "com.example.chat",
    "com.googlecode.iterm2", "com.apple.Passwords", "COM.EXAMPLE.CHAT", "com.example.other",
  ]
  private static let addresses = [
    "https://bank.example/a?q=1#f", "https://www.bank.example/", "https://news.example/story?token=abc#top",
    "http://news.example:8080/x", "view-source:https://bank.example/", "not an address", "https://",
    "https://user:pw@news.example/", "ftp://files.example/",
  ]
  private static let titles = ["Story", "token=abc", "Secret", "", "top"]

  private static func reading(_ generator: inout SeededGenerator) -> WindowReading {
    let app = apps.randomElement(using: &generator)
    let listed = [apps[1], apps[3], apps[4]].filter { _ in Bool.random(using: &generator) }
    let tab: TabAnswer? =
      switch Int.random(in: 0..<5, using: &generator) {
      case 0: nil
      case 1: .privateWindow
      case 2: .unreadable(.failed)
      default:
        .tab(address: addresses.randomElement(using: &generator) ?? "", title: titles.randomElement(using: &generator))
      }
    return WindowReading(
      app: app, appName: Bool.random(using: &generator) ? "Name" : nil, webAddressApps: listed,
      declaresWebAddresses: Bool.random(using: &generator),
      manifestParent: Bool.random(using: &generator) ? apps[1] : nil,
      startAddress: Bool.random(using: &generator) ? addresses.randomElement(using: &generator) : nil,
      title: titles.randomElement(using: &generator),
      document: Bool.random(using: &generator) ? "/Users/example/x" : nil,
      documentKind: Bool.random(using: &generator) ? .file : nil, tab: tab)
  }

  private static func settings(_ generator: inout SeededGenerator) -> CaptureSettings {
    CaptureSettings(
      windows: Bool.random(using: &generator), chromeTabs: Bool.random(using: &generator),
      excludedApps: apps.filter { _ in Int.random(in: 0..<4, using: &generator) == 0 },
      excludedSites: ["bank.example", "news.example", "files.example"].filter { _ in
        Int.random(in: 0..<3, using: &generator) == 0
      })
  }

  private static func cases(seed: UInt64, count: Int = 4000) -> [(WindowReading, CaptureSettings)] {
    var generator = SeededGenerator(seed: seed)
    return (0..<count).map { _ in (reading(&generator), settings(&generator)) }
  }

  @Test func theResultsForAPrivateWindowAnExcludedAppAndAnExcludedSiteAreEqual() {
    let browser = sampleReading(app: "com.example.browser", webAddressApps: ["com.example.browser"])
    let privateWindow = WindowPrivacy.filter(
      WindowReading(
        app: browser.app, appName: "A", webAddressApps: browser.webAddressApps, declaresWebAddresses: false,
        manifestParent: nil, startAddress: nil, title: "t", document: nil, documentKind: nil, tab: .privateWindow),
      settings: .defaults)
    let excludedApp = WindowPrivacy.filter(
      sampleReading(app: "com.example.chat", title: "Other"), settings: sampleSettings(apps: ["com.example.chat"]))
    let excludedSite = WindowPrivacy.filter(
      sampleReading(
        app: "com.example.browser", webAddressApps: ["com.example.browser"],
        tab: .tab(address: "https://bank.example/", title: "Bank")),
      settings: sampleSettings(sites: ["bank.example"]))
    #expect(privateWindow == excludedApp)
    #expect(excludedApp == excludedSite)
    #expect(excludedSite == .withheld)
  }

  @Test func noBrowserOrWebAppHasADocumentOrATitleNoTabGave() {
    for (reading, settings) in Self.cases(seed: 11) {
      guard case .shown(let window) = WindowPrivacy.filter(reading, settings: settings) else { continue }
      guard WindowPrivacy.kind(of: reading) != .other else { continue }
      #expect(window.document == nil && window.documentKind == nil, "\(reading)")
      if let title = window.title {
        guard case .tab(_, let given?) = reading.tab else {
          Issue.record("a title no tab gave: \(reading)")
          continue
        }
        #expect(given.hasPrefix(title), "\(reading)")
      }
    }
  }

  @Test func everyShownWebAppHasAnOriginTheSettingsDoNotExcludeAndNothingElseHasOne() {
    for (reading, settings) in Self.cases(seed: 12) {
      let front = WindowPrivacy.filter(reading, settings: settings)
      guard case .shown(let window) = front else { continue }
      if case .webApp(let parent) = WindowPrivacy.kind(of: reading) {
        let origin = window.webApp
        #expect(origin?.parent == parent, "\(reading)")
        #expect(!settings.excludes(app: parent), "\(reading)")
        #expect(origin.map { !settings.excludes(host: $0.host) } == true, "\(reading)")
        #expect(window.title == nil && window.document == nil && window.address == nil, "\(reading)")
      } else {
        #expect(window.webApp == nil, "\(reading)")
      }
    }
  }

  @Test func noStoredAddressHasAQueryAndNoExcludedAppOrSiteIsShown() {
    for (reading, settings) in Self.cases(seed: 13) {
      guard case .shown(let window) = WindowPrivacy.filter(reading, settings: settings) else { continue }
      #expect(!settings.excludes(app: window.app), "\(reading)")
      #expect(!WindowPrivacy.alwaysExcluded.map { $0.lowercased() }.contains(window.app.lowercased()), "\(reading)")
      if let address = window.address {
        #expect(!(address.path ?? "").contains("?") && !(address.path ?? "").contains("#"), "\(reading)")
        if let host = address.host { #expect(!settings.excludes(host: host), "\(reading)") }
      }
    }
  }

  @Test func withAnEmptyListNothingOfTheWindowIsStoredExceptForTheNamedTerminal() {
    var generator = SeededGenerator(seed: 14)
    for _ in 0..<2000 {
      let base = Self.reading(&generator)
      let reading = WindowReading(
        app: base.app, appName: base.appName, webAddressApps: [], declaresWebAddresses: base.declaresWebAddresses,
        manifestParent: base.manifestParent, startAddress: base.startAddress, title: base.title,
        document: base.document, documentKind: base.documentKind, tab: base.tab)
      guard case .shown(let window) = WindowPrivacy.filter(reading, settings: Self.settings(&generator)) else {
        continue
      }
      if WindowPrivacy.noBrowsers.contains(window.app.lowercased()) { continue }
      #expect(window.document == nil && window.documentKind == nil, "\(reading)")
      if let title = window.title {
        guard case .tab(_, let given?) = reading.tab else {
          Issue.record("a title no tab gave: \(reading)")
          continue
        }
        #expect(given.hasPrefix(title), "\(reading)")
      }
    }
  }

  private static func longText(_ limit: Int, _ generator: inout SeededGenerator) -> String {
    let count = [1, limit - 1, limit, limit + 1, limit * 2].randomElement(using: &generator) ?? limit
    return String(repeating: Bool.random(using: &generator) ? "a" : "é", count: count)
  }

  private static func longAddress(_ generator: inout SeededGenerator) -> String {
    let scheme = Bool.random(using: &generator) ? "https" : longText(64, &generator)
    let host = Bool.random(using: &generator) ? "news.example" : longText(253, &generator)
    let port = ["", ":0", ":1", ":65535", ":65536"].randomElement(using: &generator) ?? ""
    let end = ["", "?q=1", "#f", "%3Fq", ";a"].randomElement(using: &generator) ?? ""
    return "\(scheme)://\(host)\(port)/\(longText(1024, &generator))\(end)"
  }

  private static func longReading(_ generator: inout SeededGenerator) -> WindowReading {
    let base = reading(&generator)
    let tab: TabAnswer? =
      Bool.random(using: &generator)
      ? .tab(address: longAddress(&generator), title: longText(300, &generator)) : base.tab
    return WindowReading(
      app: Bool.random(using: &generator) ? longText(255, &generator) : base.app, appName: longText(255, &generator),
      webAddressApps: base.webAddressApps, declaresWebAddresses: base.declaresWebAddresses,
      manifestParent: Bool.random(using: &generator) ? longText(255, &generator) : nil,
      startAddress: longAddress(&generator), title: longText(300, &generator),
      document: "/" + longText(1024, &generator), documentKind: base.documentKind, tab: tab)
  }

  @Test func whatTheFilterGivesIsAlwaysAValidObservation() {
    var generator = SeededGenerator(seed: 16)
    for number in 0..<6000 {
      let reading = number.isMultiple(of: 2) ? Self.reading(&generator) : Self.longReading(&generator)
      let front = WindowPrivacy.filter(reading, settings: Self.settings(&generator))
      let observation = Observation(id: "id-1", source: .window, at: 1, sessionID: nil, data: .windowFront(front))
      #expect(throws: Never.self, "\(reading)") { try observation.validate() }
    }
  }

  @Test func theSameInputGivesTheSameResult() {
    for (reading, settings) in Self.cases(seed: 15, count: 500) {
      #expect(WindowPrivacy.filter(reading, settings: settings) == WindowPrivacy.filter(reading, settings: settings))
    }
  }
}
