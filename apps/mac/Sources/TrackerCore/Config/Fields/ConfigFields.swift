import Foundation

/// The one description of the configuration file: every key with its type, range and default.
enum ConfigFields {
  static let file = ConfigType.map([
    version, settings, clients, ignoredFolders, sharedFolders, ignoredSites, ignoredApps, capture,
  ])
  static let version = ConfigKey("version", .integer(currentVersion...currentVersion), isRequired: true)
  static let settings = ConfigKey("settings", .map(Settings.all.map(\.key)))
  static let clients = ConfigKey("clients", .list(.map(Client.keys)))
  static let ignoredFolders = ConfigKey("ignoredFolders", .list(folderPath))
  static let sharedFolders = ConfigKey("sharedFolders", .list(.map(SharedFolder.all.map(\.key))))
  static let ignoredSites = ConfigKey("ignoredSites", .list(.map(Site.pattern.map(\.key))))
  static let ignoredApps = ConfigKey("ignoredApps", .list(bundle))
  static let capture = ConfigKey("capture", .map(Capture.keys))

  static let host = ConfigType.host(maximumLength: WebAddress.hostLimit)
  static let bundle = ConfigType.bundle(maximumLength: WindowPrivacy.identifierLimit)
  static let folderPath = ConfigType.path(maximumLength: 1024)
  static let currentVersion = 1
  static let identifierLength = 1...64
  static let nameLength = 1...100

  private static let identifier = ConfigType.text(length: identifierLength, pattern: "^[a-z0-9]+(-[a-z0-9]+)*$")
  private static let name = ConfigType.line(length: nameLength)

  /// The keys under `settings`.
  enum Settings {
    static let idleAfterSeconds = ConfigSetting<GlobalSettings, Int>(
      "idleAfterSeconds", .integer(120...3600), defaultValue: 180, value: { $0.idleAfterSeconds })
    static let attendedWaitLimitSeconds = ConfigSetting<GlobalSettings, Int>(
      "attendedWaitLimitSeconds", .integer(0...7200), defaultValue: 900, value: { $0.attendedWaitLimitSeconds })
    static let readingSecondsPer1000Tokens = ConfigSetting<GlobalSettings, Int>(
      "readingSecondsPer1000Tokens", .integer(0...3600), defaultValue: 180, value: { $0.readingSecondsPer1000Tokens })
    static let readingLimitSeconds = ConfigSetting<GlobalSettings, Int>(
      "readingLimitSeconds", .integer(0...3600), defaultValue: 600, value: { $0.readingLimitSeconds })
    static let agentRunLimitSeconds = ConfigSetting<GlobalSettings, Int>(
      "agentRunLimitSeconds", .integer(60...86400), defaultValue: 7200, value: { $0.agentRunLimitSeconds })
    static let roundingStepMinutes = ConfigSetting<GlobalSettings, Int>(
      "roundingStepMinutes", .integer(1...60), defaultValue: 15, value: { $0.roundingStepMinutes })
    static let roundingMode = ConfigSetting<GlobalSettings, RoundingMode>(
      "roundingMode", .choice([RoundingMode.up, .nearest, .none].map(\.rawValue)), defaultValue: .up,
      value: { $0.roundingMode })

    static let all: [ConfigField<GlobalSettings>] = [
      idleAfterSeconds.field, attendedWaitLimitSeconds.field, readingSecondsPer1000Tokens.field,
      readingLimitSeconds.field, agentRunLimitSeconds.field, roundingStepMinutes.field, roundingMode.field,
    ]
  }

  /// The billing terms, directly in a client's map. `rate`, `currency` and `agentRate` carry their day together.
  enum Terms {
    private static let amount = ConfigType.amount(maximumDecimals: 4)

    static let rate = ConfigSetting<BillingTerms, Decimal?>(
      "rate", amount, defaultValue: nil, value: { $0.rate?.perHour })
    static let currency = ConfigSetting<BillingTerms, String?>(
      "currency", .currency, defaultValue: nil, value: { ($0.rate ?? $0.agentRate)?.currency })
    static let agentBilled = ConfigSetting<BillingTerms, Bool>(
      "agentBilled", .boolean, defaultValue: true, value: { $0.agentBilled })
    /// Without it, the client's rate.
    static let agentRate = ConfigSetting<BillingTerms, Decimal?>(
      "agentRate", amount, defaultValue: nil, value: { $0.agentRate?.perHour })
    static let agentGrouping = ConfigSetting<BillingTerms, AgentGrouping>(
      "agentGrouping", .choice([AgentGrouping.separate, .merged].map(\.rawValue)), defaultValue: .separate,
      value: { $0.agentGrouping })
    static let attendedWaitBilled = ConfigSetting<BillingTerms, Bool>(
      "attendedWaitBilled", .boolean, defaultValue: true, value: { $0.attendedWaitBilled })
    static let attendedWaitLimitSeconds = override(
      Settings.attendedWaitLimitSeconds, value: { $0.attendedWaitLimitSeconds })
    static let roundingStepMinutes = override(Settings.roundingStepMinutes, value: { $0.roundingStepMinutes })
    static let roundingMode = override(Settings.roundingMode, value: { $0.roundingMode })

    static let all: [ConfigField<BillingTerms>] = [
      rate.field, currency.field, agentBilled.field, agentRate.field, agentGrouping.field, attendedWaitBilled.field,
      attendedWaitLimitSeconds.field, roundingStepMinutes.field, roundingMode.field,
    ]

    /// A client's own value for a global setting, under the same key. Without it, the global value.
    private static func override<Value: ConfigText>(
      _ setting: ConfigSetting<GlobalSettings, Value>, value: @escaping @Sendable (BillingTerms) -> Value?
    ) -> ConfigSetting<BillingTerms, Value?> {
      ConfigSetting(setting.field.key.name, setting.field.key.type, defaultValue: nil, value: value)
    }
  }

  enum Client {
    static let id = ConfigKey("id", identifier, isRequired: true)
    static let name = ConfigField<ConfigClient>(
      key: ConfigKey("name", ConfigFields.name, isRequired: true), text: { $0.name })
    static let archived = ConfigSetting<ConfigClient, Bool>(
      "archived", .boolean, defaultValue: false, value: { $0.archived })
    static let projects = ConfigKey("projects", .list(.map(Project.keys)))
    static let folders = ConfigKey("folders", .list(.map(Folder.all.map(\.key))))
    static let sites = ConfigKey("sites", .list(.map(Site.keys)))
    static let apps = ConfigKey("apps", .list(.map(App.all.map(\.key))))

    static let keys: [ConfigKey] =
      [id, name.key, archived.field.key] + Terms.all.map(\.key) + [projects, folders, sites, apps]
  }

  enum Project {
    static let id = Client.id
    static let name = ConfigField<ConfigProject>(key: Client.name.key, text: { $0.name })
    static let archived = ConfigSetting<ConfigProject, Bool>(
      "archived", .boolean, defaultValue: false, value: { $0.archived })

    static let keys: [ConfigKey] = [id, name.key, archived.field.key]
  }

  enum Folder {
    static let path = ConfigField<ConfigFolder>(
      key: ConfigKey("path", folderPath, isRequired: true), text: { $0.path })
    static let project = ConfigSetting<ConfigFolder, String?>(
      "project", identifier, defaultValue: nil, value: { $0.projectID })

    static let all: [ConfigField<ConfigFolder>] = [path, project.field]
  }

  enum SharedFolder {
    static let path = ConfigField<ConfigSharedFolder>(key: Folder.path.key, text: { $0.path })

    static let all: [ConfigField<ConfigSharedFolder>] = [path]
  }

  enum Site {
    static let host = ConfigField<SitePattern>(
      key: ConfigKey("host", ConfigFields.host, isRequired: true), text: { $0.host })
    static let port = ConfigSetting<SitePattern, Int?>(
      "port", .integer(WebAddress.portRange), defaultValue: nil, value: { $0.port })
    static let path = ConfigSetting<SitePattern, String?>(
      "path", .sitePath(maximumLength: WindowPrivacy.pathLimit), defaultValue: nil, value: { $0.path })
    static let project = ConfigSetting<ConfigSite, String?>(
      "project", identifier, defaultValue: nil, value: { $0.projectID })

    static let pattern: [ConfigField<SitePattern>] = [host, port.field, path.field]
    static let keys: [ConfigKey] = pattern.map(\.key) + [project.field.key]
  }

  enum App {
    static let bundle = ConfigField<ConfigApp>(
      key: ConfigKey("bundle", ConfigFields.bundle, isRequired: true), text: { $0.bundleID })
    static let project = ConfigSetting<ConfigApp, String?>(
      "project", identifier, defaultValue: nil, value: { $0.projectID })

    static let all: [ConfigField<ConfigApp>] = [bundle, project.field]
  }

  enum Capture {
    static let windows = ConfigSetting<CaptureSettings, Bool>(
      "windows", .boolean, defaultValue: CaptureSettings.defaults.windows, value: { $0.windows })
    static let chromeTabs = ConfigSetting<CaptureSettings, Bool>(
      "chromeTabs", .boolean, defaultValue: CaptureSettings.defaults.chromeTabs, value: { $0.chromeTabs })
    static let excludedApps = ConfigKey("excludedApps", .list(ConfigFields.bundle))
    static let excludedSites = ConfigKey("excludedSites", .list(ConfigFields.host))

    static let switches: [ConfigField<CaptureSettings>] = [windows.field, chromeTabs.field]
    static let keys: [ConfigKey] = switches.map(\.key) + [excludedApps, excludedSites]
  }
}
