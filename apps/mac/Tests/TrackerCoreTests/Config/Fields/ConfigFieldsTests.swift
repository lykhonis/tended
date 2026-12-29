import Testing

@testable import TrackerCore

@Suite struct ConfigFieldsTests {
  private let wait = ConfigType.integer(0...7200)
  private let step = ConfigType.integer(1...60)
  private let mode = ConfigType.choice(["up", "nearest", "none"])

  @Test func theSettingsAreDescribed() {
    #expect(
      ConfigFields.Settings.all.map(\.key) == [
        dated("idleAfterSeconds", .integer(120...3600), "180"),
        dated("attendedWaitLimitSeconds", wait, "600"),
        dated("readingSecondsPer1000Tokens", .integer(0...3600), "180"),
        dated("readingLimitSeconds", .integer(0...3600), "600"),
        dated("agentRunLimitSeconds", .integer(60...86400), "7200"),
        dated("roundingStepMinutes", step, "15"),
        dated("roundingMode", mode, "up"),
      ])
  }

  @Test func theBillingTermsAreDescribed() {
    #expect(
      ConfigFields.Terms.all.map(\.key) == [
        dated("rate", .amount(maximumDecimals: 4), nil),
        dated("currency", .currency, nil),
        dated("agentBilled", .boolean, "true"),
        dated("agentRate", .amount(maximumDecimals: 4), nil),
        dated("agentGrouping", .choice(["separate", "merged"]), "separate"),
        dated("attendedWaitBilled", .boolean, "true"),
        dated("attendedWaitLimitSeconds", wait, nil),
        dated("roundingStepMinutes", step, nil),
        dated("roundingMode", mode, nil),
      ])
  }

  @Test func theFileIsDescribedFromItsRoot() {
    let id = ConfigKey(
      "id", .text(length: 1...64, pattern: "^[a-z0-9]+(-[a-z0-9]+)*$"), isRequired: true, carriesDay: false)
    let name = ConfigKey("name", .line(length: 1...100), isRequired: true, carriesDay: false)
    let archived = ConfigKey("archived", .boolean, defaultText: "false", carriesDay: false)
    let folder = ConfigType.map([
      ConfigKey("path", .path(maximumLength: 1024), isRequired: true, carriesDay: true),
      ConfigKey("project", id.type, carriesDay: true),
    ])
    let client = ConfigType.map(
      [id, name, archived] + ConfigFields.Terms.all.map(\.key) + [
        ConfigKey("projects", .list(.map([id, name, archived])), carriesDay: false),
        ConfigKey("folders", .list(folder), carriesDay: true),
      ])
    #expect(
      ConfigFields.file
        == .map([
          ConfigKey("version", .integer(1...1), isRequired: true, carriesDay: false),
          ConfigKey("settings", .map(ConfigFields.Settings.all.map(\.key)), carriesDay: true),
          ConfigKey("clients", .list(client), carriesDay: false),
          ConfigKey("ignoredFolders", .list(.path(maximumLength: 1024)), carriesDay: true),
        ]))
  }

  private func dated(_ name: String, _ type: ConfigType, _ defaultText: String?) -> ConfigKey {
    ConfigKey(name, type, defaultText: defaultText, carriesDay: true)
  }
}
