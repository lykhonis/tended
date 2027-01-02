import Testing

@testable import TrackerCore

@Suite struct ConfigFieldsTests {
  private let wait = ConfigType.integer(0...7200)
  private let step = ConfigType.integer(1...60)
  private let mode = ConfigType.choice(["up", "nearest", "none"])

  @Test func theSettingsAreDescribed() {
    #expect(
      ConfigFields.Settings.all.map(\.key) == [
        key("idleAfterSeconds", .integer(120...3600), "180"),
        key("attendedWaitLimitSeconds", wait, "900"),
        key("readingSecondsPer1000Tokens", .integer(0...3600), "180"),
        key("readingLimitSeconds", .integer(0...3600), "600"),
        key("agentRunLimitSeconds", .integer(60...86400), "7200"),
        key("roundingStepMinutes", step, "15"),
        key("roundingMode", mode, "up"),
      ])
  }

  @Test func theBillingTermsAreDescribed() {
    #expect(
      ConfigFields.Terms.all.map(\.key) == [
        key("rate", .amount(maximumDecimals: 4), nil),
        key("currency", .currency, nil),
        key("agentBilled", .boolean, "true"),
        key("agentRate", .amount(maximumDecimals: 4), nil),
        key("agentGrouping", .choice(["separate", "merged"]), "separate"),
        key("attendedWaitBilled", .boolean, "true"),
        key("attendedWaitLimitSeconds", wait, nil),
        key("roundingStepMinutes", step, nil),
        key("roundingMode", mode, nil),
      ])
  }

  @Test func theFileIsDescribedFromItsRoot() {
    let id = ConfigKey("id", .text(length: 1...64, pattern: "^[a-z0-9]+(-[a-z0-9]+)*$"), isRequired: true)
    let name = ConfigKey("name", .line(length: 1...100), isRequired: true)
    let archived = ConfigKey("archived", .boolean, defaultText: "false")
    let folder = ConfigType.map([
      ConfigKey("path", .path(maximumLength: 1024), isRequired: true),
      ConfigKey("project", id.type),
    ])
    let host = ConfigType.host(maximumLength: 253)
    let bundle = ConfigType.bundle(maximumLength: 255)
    let site = [
      ConfigKey("host", host, isRequired: true), ConfigKey("port", .integer(1...65_535)),
      ConfigKey("path", .sitePath(maximumLength: 1024)),
    ]
    let capture = ConfigType.map([
      key("windows", .boolean, "false"), key("chromeTabs", .boolean, "false"), key("excludedApps", .list(bundle), nil),
      key("excludedSites", .list(host), nil),
    ])
    let client = ConfigType.map(
      [id, name, archived] + ConfigFields.Terms.all.map(\.key) + [
        ConfigKey("projects", .list(.map([id, name, archived]))),
        ConfigKey("folders", .list(folder)),
        ConfigKey("sites", .list(.map(site + [ConfigKey("project", id.type)]))),
        ConfigKey("apps", .list(.map([ConfigKey("bundle", bundle, isRequired: true), ConfigKey("project", id.type)]))),
      ])
    #expect(
      ConfigFields.file
        == .map([
          ConfigKey("version", .integer(1...1), isRequired: true),
          ConfigKey("settings", .map(ConfigFields.Settings.all.map(\.key))),
          ConfigKey("clients", .list(client)),
          ConfigKey("ignoredFolders", .list(.path(maximumLength: 1024))),
          ConfigKey(
            "sharedFolders", .list(.map([ConfigKey("path", .path(maximumLength: 1024), isRequired: true)]))),
          ConfigKey("ignoredSites", .list(.map(site))),
          ConfigKey("ignoredApps", .list(bundle)),
          ConfigKey("capture", capture),
        ]))
  }

  private func key(_ name: String, _ type: ConfigType, _ defaultText: String?) -> ConfigKey {
    ConfigKey(name, type, defaultText: defaultText)
  }
}
