import Testing

@testable import TrackerApp

@MainActor @Suite struct SettingsModelTests {
  @Test func aStoredPaneIsTheOneTheWindowOpensWith() {
    let preferences = MemoryPreferences()
    preferences.store("recording", for: .settingsPane)
    #expect(SettingsModel(preferences: preferences).pane == .recording)
  }

  @Test func withoutAStoredPaneTheWindowOpensWithGeneral() {
    #expect(SettingsModel(preferences: MemoryPreferences()).pane == .general)
  }

  @Test func aStoredTextThatNamesNoPaneGivesGeneral() {
    let preferences = MemoryPreferences()
    preferences.store("nothing", for: .settingsPane)
    #expect(SettingsModel(preferences: preferences).pane == .general)
  }

  @Test func eachChangeStoresTheRawValueAtOnce() {
    let preferences = MemoryPreferences()
    let model = SettingsModel(preferences: preferences)
    model.pane = .recording
    #expect(preferences.string(for: .settingsPane) == "recording")
    model.pane = .general
    #expect(preferences.string(for: .settingsPane) == "general")
  }

  @Test func aModelThatWasOnlyMadeHasStoredNothing() {
    let preferences = MemoryPreferences()
    _ = SettingsModel(preferences: preferences)
    #expect(preferences.string(for: .settingsPane) == nil)
  }
}
