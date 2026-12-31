import Testing
import TrackerCore

@Suite struct WindowFilterTests {
  private let browser = "com.example.browser"
  private let pwa = "com.example.browser.app.abc"

  private func filtered(_ reading: WindowReading, _ settings: CaptureSettings = sampleSettings()) -> WindowFront {
    WindowPrivacy.filter(reading, settings: settings)
  }

  private func shown(_ front: WindowFront) -> ShownWindow? {
    if case .shown(let window) = front { return window }
    return nil
  }

  private func chromeTab(_ address: String, title: String? = "Page") -> TabAnswer {
    .tab(address: address, title: title)
  }

  @Test func noAppIsNone() {
    #expect(filtered(sampleReading(app: nil, title: "Secret")) == .none)
  }

  @Test func anEmptyAppIsWithheld() {
    #expect(filtered(sampleReading(app: "")) == .withheld)
  }

  @Test(arguments: ["com.apple.Passwords", "com.apple.keychainaccess", "COM.APPLE.PASSWORDS"])
  func aPasswordAppIsWithheldWithEmptySettings(_ app: String) {
    #expect(filtered(sampleReading(app: app, title: "Secret"), .defaults) == .withheld)
  }

  @Test func anExcludedAppIsWithheld() {
    let reading = sampleReading(app: "com.example.chat", title: "Secret")
    #expect(filtered(reading, sampleSettings(apps: ["COM.example.CHAT"])) == .withheld)
  }

  @Test func aWebAppOfAnExcludedParentIsWithheld() {
    let reading = sampleReading(app: pwa, manifestParent: browser, startAddress: "https://news.example/")
    #expect(filtered(reading, sampleSettings(apps: [browser])) == .withheld)
  }

  @Test func aWebAppBelowAnExcludedListedAppIsWithheld() {
    let reading = sampleReading(app: pwa, webAddressApps: [browser], startAddress: "https://news.example/")
    #expect(filtered(reading, sampleSettings(apps: [browser])) == .withheld)
  }

  @Test func aManifestParentThatIsExcludedWithholdsEvenWhenTheKindIsOther() {
    let reading = sampleReading(app: "com.googlecode.iterm2", manifestParent: browser, title: "Secret")
    #expect(filtered(reading, sampleSettings(apps: [browser])) == .withheld)
  }

  @Test func aPrivateWindowIsWithheld() {
    let reading = sampleReading(app: browser, webAddressApps: [browser], tab: .privateWindow)
    #expect(filtered(reading) == .withheld)
  }

  @Test func aTabOnAnExcludedHostIsWithheld() {
    let settings = sampleSettings(sites: ["bank.example"])
    for address in ["https://bank.example/a", "https://WWW.Bank.Example:8443/a?q#f", "https://user:pw@bank.example/"] {
      let reading = sampleReading(app: browser, webAddressApps: [browser], tab: chromeTab(address))
      #expect(filtered(reading, settings) == .withheld, "\(address)")
    }
  }

  @Test func aTabOnAnotherHostIsShown() {
    let reading = sampleReading(app: browser, webAddressApps: [browser], tab: chromeTab("https://mybank.example/a"))
    #expect(shown(filtered(reading, sampleSettings(sites: ["bank.example"]))) != nil)
  }

  @Test(arguments: [
    (nil as String?, "no start address"),
    ("not an address", "no address"),
    ("ftp://news.example/", "another scheme"),
    ("view-source:https://news.example/", "another scheme with a host inside"),
    ("https:///path", "no host"),
    ("https://news.example:0/", "a port of 0"),
  ])
  func aWebAppWithoutAReadableStartAddressIsWithheld(_ example: (String?, String)) {
    let reading = sampleReading(app: pwa, manifestParent: browser, startAddress: example.0)
    #expect(filtered(reading) == .withheld, "\(example.1)")
  }

  @Test func aWebAppOfAnExcludedSiteOrBelowItIsWithheld() {
    let settings = sampleSettings(sites: ["bank.example"])
    for address in ["https://bank.example/", "https://www.bank.example/x", "http://BANK.example"] {
      let reading = sampleReading(app: pwa, manifestParent: browser, startAddress: address)
      #expect(filtered(reading, settings) == .withheld, "\(address)")
    }
  }

  @Test func aWebAppThatIsShownHoldsItsParentAndHostAndNothingElse() {
    let reading = sampleReading(
      app: pwa, appName: "News", manifestParent: browser, startAddress: "HTTPS://User:pw@News.Example:8443/home?q#f",
      title: "Secret", document: "/Users/example/secret.txt", documentKind: .file,
      tab: chromeTab("https://news.example/story"))
    #expect(
      filtered(reading)
        == .shown(
          ShownWindow(
            app: pwa, appName: "News", title: nil, document: nil, documentKind: nil, address: nil,
            webApp: WebAppOrigin(parent: browser, host: "news.example"))))
  }

  @Test func aWebAppToldByTheListHoldsTheListedParent() {
    let reading = sampleReading(app: pwa, webAddressApps: [browser], startAddress: "https://news.example/")
    #expect(shown(filtered(reading))?.webApp == WebAppOrigin(parent: browser, host: "news.example"))
  }

  @Test func aWebAppWithAnEmptyParentIsWithheld() {
    let reading = sampleReading(app: pwa, manifestParent: "", startAddress: "https://news.example/")
    #expect(filtered(reading) == .withheld)
  }

  @Test func aBrowserWithATabHoldsTheAddressAndTheTitleAndNoWebApp() throws {
    let reading = sampleReading(
      app: browser, appName: "Browser", webAddressApps: [browser], title: "Window title", document: "/Users/example/x",
      tab: chromeTab("https://News.Example/story?q=1#top", title: "Story"))
    let window = try #require(shown(filtered(reading)))
    #expect(window.address == WebAddress(scheme: "https", host: "news.example", port: nil, path: "/story"))
    #expect(window.title == "Story")
    #expect(window.document == nil && window.documentKind == nil && window.webApp == nil)
    #expect(window.appName == "Browser")
  }

  @Test func aBrowserWithoutATabHoldsTheAppOnly() {
    let reading = sampleReading(
      app: browser, appName: "Browser", webAddressApps: [browser], title: "Window title",
      document: "/Users/example/x", documentKind: .file, tab: nil)
    #expect(filtered(reading) == shownApp(browser, name: "Browser"))
  }

  @Test(arguments: [TabFailure.noPermission, .noWindow, .changed, .failed])
  func anUnreadableTabHoldsTheAppOnly(_ failure: TabFailure) {
    let reading = sampleReading(app: browser, webAddressApps: [browser], title: "Secret", tab: .unreadable(failure))
    #expect(filtered(reading) == shownApp(browser, name: "Editor"))
  }

  @Test func aTabWithAnAddressNoOneAcceptsHoldsTheAppOnly() {
    let reading = sampleReading(app: browser, webAddressApps: [browser], tab: chromeTab("not an address"))
    #expect(filtered(reading) == shownApp(browser, name: "Editor"))
  }

  @Test func anAppOfTheKindOtherWithATabHoldsTheAddressAndTheTabsTitleOnly() {
    let reading = sampleReading(
      title: "Window title", document: "/Users/example/x", documentKind: .file,
      tab: chromeTab("https://news.example/story?q=1", title: "Story"))
    #expect(
      filtered(reading)
        == .shown(
          ShownWindow(
            app: "com.example.editor", appName: "Editor", title: "Story", document: nil, documentKind: nil,
            address: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/story"), webApp: nil)))
  }

  @Test func aTabAnswerThatGivesNoAddressNeverGivesTheWindowsTitleOrDocument() {
    let answers: [TabAnswer] = [chromeTab("not an address"), .unreadable(.failed), .unreadable(.noPermission)]
    for answer in answers {
      let reading = sampleReading(
        title: "Window title", document: "/Users/example/x", documentKind: .file, tab: answer)
      #expect(filtered(reading) == shownApp("com.example.editor", name: "Editor"), "\(answer)")
    }
  }

  @Test func aWebAppNeverHasAnAddressWhateverTheTabSays() throws {
    let reading = sampleReading(
      app: pwa, manifestParent: browser, startAddress: "https://news.example/",
      tab: chromeTab("https://news.example/story"))
    let window = try #require(shown(filtered(reading)))
    #expect(window.address == nil && window.title == nil)
  }

  @Test func aTabWithAViewSourceAddressHasNoTitle() throws {
    let reading = sampleReading(
      app: browser, webAddressApps: [browser], tab: chromeTab("view-source:https://bank.example/x?q", title: "Source"))
    let window = try #require(shown(filtered(reading, sampleSettings(sites: ["other.example"]))))
    #expect(window.title == nil)
    #expect(window.address == WebAddress(scheme: "view-source", host: nil, port: nil, path: nil))
  }

  @Test func aTitleThatHoldsTheQueryOrTheFragmentIsDropped() throws {
    let address = "https://news.example/story?token=abc123#section-9"
    for title in ["Story token=abc123", "Story section-9", "token=abc123"] {
      let reading = sampleReading(app: browser, webAddressApps: [browser], tab: chromeTab(address, title: title))
      let window = try #require(shown(filtered(reading)))
      #expect(window.title == nil, "\(title)")
      #expect(window.address?.path == "/story")
    }
  }

  @Test func aTitleThatHoldsTheEscapedQueryIsDropped() throws {
    let address = "https://news.example/story?name=a%20b"
    let reading = sampleReading(
      app: browser, webAddressApps: [browser], tab: chromeTab(address, title: "Story name=a b"))
    #expect(try #require(shown(filtered(reading))).title == nil)
  }

  @Test func aTabWithNoTitleIsShownWithout() throws {
    let reading = sampleReading(
      app: browser, webAddressApps: [browser], tab: chromeTab("https://news.example/", title: nil))
    let window = try #require(shown(filtered(reading)))
    #expect(window.title == nil)
    #expect(window.address?.host == "news.example")
  }

  @Test func aTitleIsCutTo300AndAPathTo1024() throws {
    let long = String(repeating: "x", count: 2000)
    let reading = sampleReading(
      app: browser, webAddressApps: [browser], tab: chromeTab("https://news.example/\(long)", title: long))
    let window = try #require(shown(filtered(reading)))
    #expect(window.title?.count == 300)
    #expect(window.address?.path?.count == 1024)
  }

  @Test func anAppOfTheKindOtherHoldsTitleDocumentAndItsKind() throws {
    let reading = sampleReading(
      app: "com.example.editor", appName: "Editor", title: "notes.txt", document: "/Users/example/notes.txt",
      documentKind: .file)
    #expect(
      filtered(reading)
        == .shown(
          ShownWindow(
            app: "com.example.editor", appName: "Editor", title: "notes.txt", document: "/Users/example/notes.txt",
            documentKind: .file, address: nil, webApp: nil)))
  }

  @Test func aTerminalWithAFolderKeepsTheFolderAsItsDocument() throws {
    let reading = sampleReading(
      app: "com.googlecode.iterm2", webAddressApps: ["com.googlecode.iterm2", browser], title: "shell",
      document: "/Users/example/work", documentKind: .folder)
    let window = try #require(shown(filtered(reading)))
    #expect(window.document == "/Users/example/work")
    #expect(window.documentKind == .folder)
    #expect(window.webApp == nil)
  }

  @Test func aTitleIsCutTo300ForAnotherApp() throws {
    let reading = sampleReading(title: String(repeating: "t", count: 301))
    #expect(try #require(shown(filtered(reading))).title?.count == 300)
  }

  @Test func aDocumentThatIsNoAbsolutePathIsLeftOutWithItsKind() throws {
    for document in ["relative/file.txt", "", "~/file.txt", "file:///Users/example/x"] {
      let reading = sampleReading(title: "t", document: document, documentKind: .file)
      let window = try #require(shown(filtered(reading)))
      #expect(window.document == nil && window.documentKind == nil, "\(document)")
      #expect(window.title == "t")
    }
  }

  @Test func aDocumentLongerThan1024IsLeftOutWithItsKind() throws {
    let limit = "/" + String(repeating: "d", count: 1023)
    let over = limit + "d"
    let kept = try #require(shown(filtered(sampleReading(document: limit, documentKind: .folder))))
    #expect(kept.document == limit && kept.documentKind == .folder)
    let dropped = try #require(shown(filtered(sampleReading(document: over, documentKind: .folder))))
    #expect(dropped.document == nil && dropped.documentKind == nil)
  }

  @Test func aDocumentWithoutAKindIsKeptWithoutOne() throws {
    let window = try #require(shown(filtered(sampleReading(document: "/Users/example/x", documentKind: nil))))
    #expect(window.document == "/Users/example/x" && window.documentKind == nil)
  }

  @Test func aKindWithoutADocumentIsNotKept() throws {
    let window = try #require(shown(filtered(sampleReading(document: nil, documentKind: .file))))
    #expect(window.documentKind == nil)
  }

  @Test func anEmptyTitleIsLeftOut() throws {
    #expect(try #require(shown(filtered(sampleReading(title: "")))).title == nil)
  }

  @Test func anAppNameOverTheLimitIsLeftOutAndAnAppOverTheLimitIsWithheld() throws {
    let long = String(repeating: "n", count: 256)
    #expect(try #require(shown(filtered(sampleReading(appName: long)))).appName == nil)
    #expect(filtered(sampleReading(app: long)) == .withheld)
  }

  @Test func theSettingsSwitchesDoNotChangeWhatIsStored() {
    let reading = sampleReading(title: "t")
    #expect(filtered(reading, .defaults) == filtered(reading, sampleSettings()))
  }

  @Test func anAppOf255CharactersIsShownAndOneOf256IsWithheld() {
    let limit = String(repeating: "n", count: 255)
    #expect(filtered(sampleReading(app: limit, appName: nil)) == shownApp(limit))
    #expect(filtered(sampleReading(app: limit + "n")) == .withheld)
  }
}
