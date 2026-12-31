import Testing
import TrackerCore

@Suite struct WindowKindTests {
  private let iTerm = "com.googlecode.iterm2"

  @Test func theNamedTerminalIsNoBrowser() {
    #expect(WindowPrivacy.noBrowsers == [iTerm])
    #expect(WindowPrivacy.kind(of: sampleReading(app: iTerm, webAddressApps: [iTerm])) == .other)
    #expect(WindowPrivacy.kind(of: sampleReading(app: iTerm, declaresWebAddresses: true)) == .other)
    #expect(WindowPrivacy.kind(of: sampleReading(app: iTerm, webAddressApps: [])) == .other)
  }

  @Test func theNamedTerminalWithAParentIsNoWebApp() {
    #expect(
      WindowPrivacy.kind(of: sampleReading(app: iTerm, webAddressApps: [iTerm], manifestParent: "com.example.browser"))
        == .other)
  }

  @Test func aManifestParentMakesAWebAppOfThatParent() {
    let reading = sampleReading(
      app: "com.example.browser.app.abc", webAddressApps: ["com.example.browser"], manifestParent: "com.example.browser"
    )
    #expect(WindowPrivacy.kind(of: reading) == .webApp(parent: "com.example.browser"))
  }

  @Test func aManifestParentWinsOverTheList() {
    let reading = sampleReading(
      app: "com.example.pwa", webAddressApps: ["com.example.pwa"], declaresWebAddresses: true,
      manifestParent: "com.example.browser")
    #expect(WindowPrivacy.kind(of: reading) == .webApp(parent: "com.example.browser"))
  }

  @Test func anAppTheSystemListsIsABrowser() {
    let reading = sampleReading(
      app: "com.example.browser", webAddressApps: ["com.example.browser", "com.example.other"])
    #expect(WindowPrivacy.kind(of: reading) == .browser)
  }

  @Test func theListIsComparedWithoutRegardToCase() {
    #expect(
      WindowPrivacy.kind(of: sampleReading(app: "COM.Example.Browser", webAddressApps: ["com.example.browser"]))
        == .browser)
  }

  @Test func anAppTheListLacksButWhoseManifestDeclaresHttpsIsABrowser() {
    #expect(
      WindowPrivacy.kind(of: sampleReading(app: "com.example.newbrowser", declaresWebAddresses: true)) == .browser)
  }

  @Test func anIdentifierBelowAListedOneIsAWebAppOfIt() {
    let reading = sampleReading(app: "com.example.browser.app.abc", webAddressApps: ["com.example.browser"])
    #expect(WindowPrivacy.kind(of: reading) == .webApp(parent: "com.example.browser"))
  }

  @Test func anIdentifierThatOnlyBeginsWithAListedOneIsNoWebApp() {
    let reading = sampleReading(app: "com.example.browserhelper", webAddressApps: ["com.example.browser"])
    #expect(WindowPrivacy.kind(of: reading) == .other)
  }

  @Test func theLongestListedParentIsTaken() {
    let reading = sampleReading(
      app: "com.example.browser.beta.app.x", webAddressApps: ["com.example.browser", "com.example.browser.beta"])
    #expect(WindowPrivacy.kind(of: reading) == .webApp(parent: "com.example.browser.beta"))
  }

  @Test func anIdentifierBelowTheNamedTerminalIsOther() {
    let reading = sampleReading(app: "\(iTerm).helper", webAddressApps: [iTerm, "com.example.browser"])
    #expect(WindowPrivacy.kind(of: reading) == .other)
  }

  @Test func anEmptyListMakesAnUnknownAppABrowser() {
    #expect(WindowPrivacy.kind(of: sampleReading(app: "com.example.editor", webAddressApps: [])) == .browser)
  }

  @Test func anAppTheListLacksIsOtherWhenTheListIsNotEmpty() {
    #expect(WindowPrivacy.kind(of: sampleReading(app: "com.example.editor")) == .other)
  }

  @Test func noAppIsOther() {
    #expect(WindowPrivacy.kind(of: sampleReading(app: nil)) == .other)
  }

  @Test func thePasswordAppsAreNeverRecorded() {
    #expect(WindowPrivacy.alwaysExcluded == ["com.apple.Passwords", "com.apple.keychainaccess"])
  }

  @Test func aListOfTheNamedTerminalAloneCountsAsEmpty() {
    #expect(WindowPrivacy.kind(of: sampleReading(app: "com.example.editor", webAddressApps: [iTerm])) == .browser)
  }
}
