import Testing

@testable import TrackerCore

@Suite struct StarterTextTests {
  private func version(
    _ number: Int, _ document: ConfigDocument, _ origin: ConfigOrigin, undone: Bool = false
  ) -> ConfigVersion {
    ConfigVersion(
      version: number, document: document, origin: origin, acceptedAt: 0, appliesFrom: "2026-01-04", undone: undone)
  }

  private func hasStarterText(_ versions: ConfigVersion...) -> Bool {
    ConfigHistory(versions: versions).hasStarterText
  }

  @Test func withoutAVersionInForceTheTextIsTheStarter() {
    #expect(hasStarterText())
    #expect(
      hasStarterText(
        version(1, document([client("client-a")]), .file, undone: true),
        version(2, document([client("client-b")]), .app, undone: true)))
  }

  @Test func anEmptyVersionOfTheAppHasTheStarterText() {
    #expect(hasStarterText(version(1, Config.empty, .app)))
    #expect(
      hasStarterText(version(1, Config.empty, .app), version(2, document([client("client-a")]), .file, undone: true)))
  }

  @Test func aVersionOfTheAppWithAClientHasNot() {
    #expect(!hasStarterText(version(1, Config.empty, .app), version(2, document([client("client-a")]), .app)))
  }

  @Test func anEmptyVersionOfTheFileHasNotBecauseItCanHoldComments() {
    #expect(!hasStarterText(version(1, Config.empty, .file)))
  }
}
