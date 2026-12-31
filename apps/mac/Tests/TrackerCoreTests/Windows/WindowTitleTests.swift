import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct WindowTitleTests {
  private let browser = "com.example.browser"

  private func reading(_ address: String, title: String) -> WindowReading {
    sampleReading(app: browser, webAddressApps: [browser], tab: .tab(address: address, title: title))
  }

  private func titleOf(_ address: String, title: String) -> String? {
    guard case .shown(let window) = WindowPrivacy.filter(reading(address, title: title), settings: .defaults) else {
      return nil
    }
    return window.title
  }

  @Test(arguments: [
    ("https://news.example/s?q=secret", "secret\u{301}"),
    ("https://news.example/s?q=secret", "secret\u{200D}"),
    ("https://news.example/s?q=secret", "se\u{200B}cret page"),
    ("https://news.example/s?q=secret", "SECRET\u{FE0F} page"),
    ("https://news.example/s?q=secret", "sec\u{AD}ret"),
    ("https://news.example/s?q=secrete", "secrete\u{301}"),
    ("https://news.example/s?q=caf%C3%A9", "cafe\u{301}"),
    ("https://news.example/s?q=cafe%CC%81", "caf\u{E9}"),
    ("https://news.example/s?q=cafe%CC%81", "cafe\u{301}"),
    ("https://news.example/s#access_token=abc123", "abc123\u{200D}"),
    ("https://news.example/s#inbox", "go to inbox\u{301}"),
  ])
  func aMarkThatShowsNothingDoesNotHideAPrivatePart(_ example: (String, String)) {
    #expect(titleOf(example.0, title: example.1) == nil, "\(example.0) with \(example.1)")
  }

  @Test(arguments: [
    ("https://news.example/s?q=my+illness+", "my illness - Google Search"),
    ("https://news.example/s?q=my%0Aillness", "my illness - Google Search"),
    ("https://news.example/s?q=my%C2%A0illness", "my illness - Google Search"),
    ("https://news.example/s?q=my+illness", "my\u{A0}illness - Google Search"),
    ("https://news.example/s?q=my++illness", "my illness - Google Search"),
    ("https://news.example/s?q=my+illness", "my \n\t illness - Google Search"),
    ("https://news.example/s?q=%20%20my+illness%20", "my illness - Google Search"),
    ("https://news.example/s?q=my+illness", "Google: my  illness"),
  ])
  func whiteSpaceIsOneSpaceAndTheEdgesAreTrimmed(_ example: (String, String)) {
    #expect(titleOf(example.0, title: example.1) == nil, "\(example.0) with \(example.1)")
  }

  @Test(arguments: [
    "https://news.example/s?q=%FF%FEabc", "https://news.example/s?q=abc%C3", "https://news.example/s?a=1&q=%C3%28xyz",
    "https://news.example/s#k=%FFabc", "https://news.example/s?q=%ED%A0%80abc",
  ])
  func aPartThatIsNoValidUtf8AfterDecodingDropsTheTitle(_ address: String) {
    #expect(titleOf(address, title: "Story") == nil, "\(address)")
  }

  @Test func aPartThatStillChangesAfterTheLastRoundDropsTheTitle() {
    func deep(_ levels: Int) -> String {
      "https://news.example/s?tok=%" + String(repeating: "25", count: levels) + "41"
    }
    #expect(titleOf(deep(6), title: "Story") == "Story")
    #expect(titleOf(deep(7), title: "Story") == "Story")
    #expect(titleOf(deep(8), title: "Story") == nil)
    #expect(titleOf(deep(30), title: "Story") == nil)
  }

  @Test func aTitleThatStillChangesAfterTheLastRoundIsDropped() {
    let title = "Story %" + String(repeating: "25", count: 12) + "41"
    #expect(titleOf("https://news.example/s", title: title) == nil)
  }

  @Test(arguments: [
    ("https://news.example/s#inbox", "Inbox (3)"),
    ("https://news.example/s#install", "Installation"),
    ("https://news.example/s#/", "Acme / Home"),
    ("https://news.example/s?1", "Page 1 of 20"),
    ("https://news.example/s?a=1&b=2", "Page 1 of 20"),
  ])
  func aShortPartOrAFragmentWithAnotherCaseKeepsTheTitle(_ example: (String, String)) {
    #expect(titleOf(example.0, title: example.1) == example.1, "\(example.0) with \(example.1)")
  }

  @Test func aFragmentWithoutAnEqualsSignIsComparedWithItsCase() {
    #expect(titleOf("https://news.example/s#inbox", title: "go to inbox") == nil)
    #expect(titleOf("https://news.example/s#inbox", title: "Inbox") == "Inbox")
  }

  @Test func theLimitsOfAnAddressTheValuesAndATitleDropTheTitleJustOverThem() {
    let long = String(repeating: "a", count: 9_000)
    #expect(titleOf("https://news.example/s?" + long, title: "Story") == nil)
    func values(_ count: Int) -> String {
      "https://news.example/s?" + (0..<count).map { "v\($0)=zzz\($0)" }.joined(separator: "&")
    }
    #expect(titleOf(values(128), title: "Story") == "Story")
    #expect(titleOf(values(129), title: "Story") == nil)
    let title = String(repeating: "x", count: 4_000)
    #expect(titleOf("https://news.example/s", title: title)?.count == 300)
    #expect(titleOf("https://news.example/s", title: title + "x") == nil)
  }

  @Test func aStartAddressWithAMarkBehindABackslashIsWithheld() {
    let settings = sampleSettings(sites: ["bank.example"])
    let reading = sampleReading(
      app: "com.example.browser.app.abc", manifestParent: browser,
      startAddress: "https://bank.example\\\u{301}@news.example/x")
    #expect(WindowPrivacy.filter(reading, settings: settings) == .withheld)
  }

  @Test func aTabAddressWithAMarkBehindABackslashGivesNoTitleAndNoAddress() {
    let settings = sampleSettings(sites: ["bank.example"])
    let tab = reading("https://bank.example\\\u{301}@news.example/x", title: "Bank")
    guard case .shown(let window) = WindowPrivacy.filter(tab, settings: settings) else {
      Issue.record("not shown")
      return
    }
    #expect(window.title == nil && window.address == nil)
  }

  @Test func a10000ValueQueryOfA100000CharacterAddressDropsTheTitleInWellUnderASecond() {
    let query = (0..<10_000).map { "k\($0)=vvvvv\($0)" }.joined(separator: "&")
    let address = "https://news.example/s?" + query + String(repeating: "a", count: 100_000)
    let title = String(repeating: "t", count: 10_000)
    let clock = ContinuousClock()
    var found: String? = "unset"
    let elapsed = clock.measure { found = titleOf(address, title: title) }
    #expect(found == nil)
    #expect(elapsed < .seconds(1), "\(elapsed)")
  }

  @Test func theLargestInputsThatAreComparedTakeWellUnderASecond() {
    let query = (0..<128).map { "k\($0)=" + String(repeating: "q", count: 40) + "\($0)" }.joined(separator: "&")
    let address = "https://news.example/s?" + query
    #expect(address.utf8.count < 8_192)
    let title = String(repeating: "t", count: 4_000)
    let clock = ContinuousClock()
    var found: String? = nil
    let elapsed = clock.measure { found = titleOf(address, title: title) }
    #expect(found?.count == 300)
    #expect(elapsed < .seconds(1), "\(elapsed)")
  }

  @Test func a100000CharacterTitleDropsInWellUnderASecond() {
    let clock = ContinuousClock()
    var found: String? = "unset"
    let elapsed = clock.measure {
      found = titleOf("https://news.example/s?q=secret", title: String(repeating: "t", count: 100_000))
    }
    #expect(found == nil)
    #expect(elapsed < .seconds(1), "\(elapsed)")
  }

  @Test(arguments: [
    ("https://news.example/s?q=\u{5929}\u{6C17}", "\u{5929}\u{6C17} - Google \u{691C}\u{7D22}"),
    ("https://news.example/s?q=caf\u{E9}", "Caf\u{E9} Paris"),
  ])
  func theMinimumCountsFourBytesOfTheDecodedValue(_ example: (String, String)) {
    #expect(titleOf(example.0, title: example.1) == nil, "\(example.0) with \(example.1)")
  }

  @Test(arguments: [
    ("https://news.example/s?q=\u{5929}", "\u{5929} news"),
    ("https://news.example/s?q=abc", "abc news"),
    ("https://news.example/s?q=\u{E9}", "\u{E9}t\u{E9}"),
  ])
  func aValueOfFewerThanFourBytesKeepsTheTitle(_ example: (String, String)) {
    #expect(titleOf(example.0, title: example.1) == example.1, "\(example.0) with \(example.1)")
  }

  @Test(arguments: [
    ("https://news.example/s?q=ab%25%32%30cd", "ab cd"),
    ("https://news.example/s?q=ab%25%33%46cd", "Story"),
    ("https://news.example/s#k=ab%25%32%30cd", "Story"),
  ])
  func anEscapeWhoseOwnDigitsWereEncodedDropsTheTitle(_ example: (String, String)) {
    #expect(titleOf(example.0, title: example.1) == nil, "\(example.0) with \(example.1)")
  }

  @Test func aTitleThatHoldsAnEscapeWhoseOwnDigitsWereEncodedIsDropped() {
    #expect(titleOf("https://news.example/s", title: "Story %25%33%46 here") == nil)
  }

  @Test(arguments: [
    ("https://news.example/s?q=50%25off", "Story"),
    ("https://news.example/s?q=100%25/x", "Story"),
    ("https://news.example/s", "Sale 50%25off"),
  ])
  func aPercentSignThatIsNoEscapeKeepsTheTitle(_ example: (String, String)) {
    #expect(titleOf(example.0, title: example.1) == example.1, "\(example.0) with \(example.1)")
  }

  @Test(arguments: [
    "https://news.example/s#a=b&secret1", "https://news.example/s#/r?secret1&x=1",
    "https://news.example/s#x=1&secret1&y=2",
  ])
  func aPartWithoutAnEqualsSignInAFragmentThatHasOneCountsAsAValue(_ address: String) {
    #expect(titleOf(address, title: "secret1") == nil, "\(address)")
  }
}
