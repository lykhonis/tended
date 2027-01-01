import AppKit
import Testing

@testable import TrackerApp

@Suite struct SettingsPaneTests {
  @Test func everyPaneHasItsOwnTitleAndSymbol() {
    #expect(Set(SettingsPane.allCases.map(\.title)).count == SettingsPane.allCases.count)
    #expect(Set(SettingsPane.allCases.map(\.symbol)).count == SettingsPane.allCases.count)
    for pane in SettingsPane.allCases {
      #expect(NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil) != nil)
    }
  }

  @Test func theSeparateOpencodeLeavesNothingInThePreferencesOfTheUser() {
    #expect(!BuildMode(isDebug: true, isInSandbox: true).mayWritePreferences)
    #expect(BuildMode(isDebug: true, isInSandbox: false).mayWritePreferences)
    #expect(BuildMode(isDebug: false, isInSandbox: false).mayWritePreferences)
  }

  @Test func thePanesAreStoredUnderTheseWords() {
    #expect(SettingsPane.allCases.map(\.rawValue) == ["general", "recording"])
  }
}
