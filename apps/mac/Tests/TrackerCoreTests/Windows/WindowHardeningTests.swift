import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct WindowHardeningTests {
  private let browser = "com.example.browser"
  private let pwa = "com.example.browser.app.abc"
  private let bank = sampleSettings(sites: ["bank.example"])

  private func tabReading(_ address: String, title: String?) -> WindowReading {
    sampleReading(app: browser, webAddressApps: [browser], tab: .tab(address: address, title: title))
  }

  private func shown(_ front: WindowFront) -> ShownWindow? {
    if case .shown(let window) = front { return window }
    return nil
  }

  private func titleOf(_ address: String, title: String) -> String? {
    shown(WindowPrivacy.filter(tabReading(address, title: title), settings: .defaults))?.title
  }

  @Test(arguments: [
    "https://bank%2Eexample/x", "https://b%61nk.example/x", "https://bank.example%2E/x",
    "https://bank.example%00/x", "https://b%C3%BCcher.example/", "https://bank.example\\@news.example/x",
    "https://bank.example\\x",
  ])
  func aTabWithAnEncodedHostGivesNoTitleAndNoAddress(_ address: String) {
    let settings = sampleSettings(sites: ["bank.example", "b\u{FC}cher.example"])
    let window = shown(WindowPrivacy.filter(tabReading(address, title: "Bank page"), settings: settings))
    #expect(window?.title == nil && window?.address == nil, "\(address)")
  }

  @Test(arguments: [
    "https://bank%2Eexample/", "https://b%61nk.example/", "https://bank.example%2E/", "https://bank.example%00/",
    "https://bank.example\\@news.example/", "https://news.example\\x",
  ])
  func aWebAppWithAnEncodedStartHostIsWithheld(_ address: String) {
    let reading = sampleReading(app: pwa, manifestParent: browser, startAddress: address)
    #expect(WindowPrivacy.filter(reading, settings: bank) == .withheld, "\(address)")
  }

  @Test func aUnicodeHostIsExcludedByItsAsciiForm() {
    let settings = sampleSettings(sites: ["b\u{FC}cher.example"])
    let reading = tabReading("https://b\u{FC}cher.example/", title: "Books")
    #expect(WindowPrivacy.filter(reading, settings: settings) == .withheld)
  }

  @Test(arguments: [
    ("https://news.example/s?token=S%2FT&q=a%20b", "n.example/s?token=S%2FT&q=a b"),
    ("https://news.example/s?name=caf%C3%A9&t=a%20b", "x.example/s?name=caf\u{E9}&t=a%20b"),
    ("https://news.example/s#access_token=a%2Bb%20c", "n.example/s#access_token=a+b%20c"),
    ("https://news.example/s?k=%FF%20x", "k=%FF x"),
    ("https://news.example/s?q=a+b", "Page q=a b"),
    ("https://news.example/s?q=a%20b", "Page q=a+b"),
    ("https://news.example/s?Q=A%2fB", "Page q=a/b"),
    ("https://news.example/s?q=%2520abc", "Page q=%20abc"),
    ("https://news.example/s?q=%zz%", "Page q=%zz%"),
  ])
  func aTitleThatHoldsAPartlyDecodedQueryOrFragmentIsDropped(_ example: (String, String)) {
    #expect(titleOf(example.0, title: example.1) == nil, "\(example.0) with \(example.1)")
  }

  @Test func aTitleThatHoldsNoQueryOrFragmentIsKept() {
    #expect(titleOf("https://news.example/s?q=a%20b#top", title: "Story of the day") == "Story of the day")
  }

  @Test func aTitleThatHoldsADecodedPartOfAQueryIsDroppedForRandomQueries() {
    let segments: [(encoded: String, forms: [String])] = [
      ("%20", [" ", "+", "%20"]), ("+", [" ", "+"]), ("%2F", ["/", "%2f", "%2F"]), ("%2B", ["+", "%2B"]),
      ("%C3%A9", ["\u{E9}", "%c3%a9"]), ("%FF", ["%FF", "%ff"]), ("%3D", ["=", "%3D"]), ("a", ["a", "A"]),
      ("b", ["b"]), ("%25", ["%", "%25"]), ("tok", ["tok", "TOK"]), ("%zz", ["%zz"]),
    ]
    var generator = SeededGenerator(seed: 21)
    for _ in 0..<2000 {
      let picked = (0..<Int.random(in: 1..<8, using: &generator)).compactMap { _ in
        segments.randomElement(using: &generator)
      }
      let query = "xyz1" + picked.map(\.encoded).joined()
      let variant = picked.map { $0.forms.randomElement(using: &generator) ?? $0.encoded }.joined()
      let address = "https://news.example/s?\(query)"
      #expect(titleOf(address, title: "Page xyz1\(variant) end") == nil, "\(address) with \(variant)")
    }
  }

  @Test func aTitleThatHoldsTheUserNameOrThePasswordIsDropped() {
    let address = "https://alice:hunter2@news.example/x"
    #expect(titleOf(address, title: "Alice at home") == nil)
    #expect(titleOf(address, title: "hunter2 tips") == nil)
    #expect(titleOf(address, title: "Story") == "Story")
    let encoded = "https://al%69ce:p%40ss@news.example/x"
    #expect(titleOf(encoded, title: "p@ss notes") == nil)
    #expect(titleOf(encoded, title: "ALICE") == nil)
  }

  @Test func anAppBelowAnExcludedAppIsWithheldWhateverItsKind() {
    let safari = sampleSettings(apps: ["com.apple.Safari"])
    let app = "com.apple.Safari.WebApp.1234"
    #expect(
      WindowPrivacy.filter(sampleReading(app: app, appName: "Bank", webAddressApps: []), settings: safari) == .withheld)
    #expect(
      WindowPrivacy.filter(
        sampleReading(app: app, appName: "Bank", webAddressApps: ["com.apple.Safari"]), settings: safari)
        == .withheld)
    #expect(WindowPrivacy.filter(sampleReading(app: app, appName: "Bank"), settings: safari) == .withheld)
    #expect(
      WindowPrivacy.filter(sampleReading(app: "com.apple.Safari.Helper", title: "t"), settings: safari) == .withheld)
  }

  @Test func anAppBelowAPasswordAppIsWithheldWithEmptySettings() {
    for app in ["com.apple.Passwords.helper", "COM.APPLE.KEYCHAINACCESS.Sub"] {
      #expect(
        WindowPrivacy.filter(sampleReading(app: app, title: "Secret"), settings: .defaults) == .withheld, "\(app)")
    }
  }

  @Test func anAppThatOnlyBeginsWithAnExcludedOneIsNotWithheld() {
    let safari = sampleSettings(apps: ["com.apple.Safari"])
    #expect(shown(WindowPrivacy.filter(sampleReading(app: "com.apple.Safarifoo"), settings: safari)) != nil)
  }

  @Test func aWebAppBelowAnExcludedParentOfItsManifestIsWithheld() {
    let reading = sampleReading(
      app: pwa, manifestParent: "com.apple.Safari.Sub", startAddress: "https://news.example/")
    #expect(WindowPrivacy.filter(reading, settings: sampleSettings(apps: ["com.apple.Safari"])) == .withheld)
  }

  @Test func withAnEmptyListAnAppThatDoesNotDeclareWebAddressesHasNoName() {
    let reading = sampleReading(app: "com.example.unknown", appName: "Bank", webAddressApps: [])
    #expect(WindowPrivacy.filter(reading, settings: .defaults) == shownApp("com.example.unknown"))
    let listedOnlyByTheTerminal = sampleReading(
      app: "com.example.unknown", appName: "Bank", webAddressApps: ["com.googlecode.iterm2"])
    #expect(WindowPrivacy.filter(listedOnlyByTheTerminal, settings: .defaults) == shownApp("com.example.unknown"))
  }

  @Test func withAnEmptyListAnAppThatDeclaresWebAddressesKeepsItsName() {
    let reading = sampleReading(
      app: "com.example.newbrowser", appName: "Browser", webAddressApps: [], declaresWebAddresses: true)
    #expect(WindowPrivacy.filter(reading, settings: .defaults) == shownApp("com.example.newbrowser", name: "Browser"))
  }

  @Test func aListedBrowserKeepsItsName() {
    let reading = sampleReading(app: browser, appName: "Browser", webAddressApps: [browser])
    #expect(WindowPrivacy.filter(reading, settings: .defaults) == shownApp(browser, name: "Browser"))
  }

  @Test(arguments: [
    ("https://news.example/s?q=my+illness", "my illness - Google Search"),
    ("https://news.example/s?token=abc123&x=1", "Story abc123"),
    ("https://news.example/s?token=abc123&x=1", "Story ABC123"),
    ("https://news.example/s?q=caf%C3%A9+noir", "Caf\u{E9} noir"),
    ("https://news.example/s#access_token=abc123&type=bearer", "Page abc123"),
    ("https://news.example/s#access_token=abc123&type=bearer", "Page bearer"),
  ])
  func aTitleThatHoldsASingleLongValueOfTheQueryOrFragmentIsDropped(_ example: (String, String)) {
    #expect(titleOf(example.0, title: example.1) == nil, "\(example.0) with \(example.1)")
  }

  @Test(arguments: [
    ("https://news.example/s?tab=1", "Story"),
    ("https://news.example/s?tab=1", "Tab 1 story"),
    ("https://news.example/s?q=abc", "abc news"),
    ("https://news.example/s?sort=new&page=2", "New stories on page 2"),
    ("https://news.example/s#access_token=abc123", "Story"),
  ])
  func aTitleThatHoldsOnlyAShortValueIsKept(_ example: (String, String)) {
    #expect(titleOf(example.0, title: example.1) == example.1, "\(example.0) with \(example.1)")
  }

  @Test func aTabPathIsCutAtASemicolon() {
    let reading = tabReading("https://news.example/s;jsessionid=ABC?x=1", title: "Story")
    #expect(shown(WindowPrivacy.filter(reading, settings: .defaults))?.address?.path == "/s")
  }
}
