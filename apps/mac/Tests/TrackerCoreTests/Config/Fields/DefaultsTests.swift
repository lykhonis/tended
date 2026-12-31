import Testing
import TrackerCore

@Suite struct DefaultsTests {
  @Test func theGlobalSettingsHaveTheirDefaults() {
    let defaults = GlobalSettings.defaults
    #expect(defaults.idleAfterSeconds == 180)
    #expect(defaults.attendedWaitLimitSeconds == 900)
    #expect(defaults.readingSecondsPer1000Tokens == 180)
    #expect(defaults.readingLimitSeconds == 600)
    #expect(defaults.agentRunLimitSeconds == 7200)
    #expect(defaults.roundingStepMinutes == 15)
    #expect(defaults.roundingMode == .up)
  }

  @Test func theBillingTermsHaveTheirDefaults() {
    let defaults = BillingTerms.defaults
    #expect(defaults.rate == nil)
    #expect(defaults.agentBilled)
    #expect(defaults.agentRate == nil)
    #expect(defaults.agentGrouping == .separate)
    #expect(defaults.attendedWaitBilled)
    #expect(defaults.attendedWaitLimitSeconds == nil)
    #expect(defaults.roundingStepMinutes == nil)
    #expect(defaults.roundingMode == nil)
  }

  @Test func theEmptyConfigurationHasTheDefaultsAndNothingElse() {
    #expect(
      Config.empty
        == ConfigDocument(
          settings: .defaults, clients: [], ignoredFolders: [], sharedFolders: [],
          ignoredSites: [], ignoredApps: [], capture: .defaults))
  }
}
