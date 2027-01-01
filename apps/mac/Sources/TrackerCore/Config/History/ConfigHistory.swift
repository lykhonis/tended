/// Every accepted version of the configuration, and which value applies on which day.
public struct ConfigHistory: Sendable, Equatable, Codable {
  private enum CodingKeys: CodingKey {
    case versions
  }

  /// Lowest number first, the undone ones included.
  let versions: [ConfigVersion]
  public let settings: SettingsHistory
  public let terms: TermsHistory
  private let folders: FolderHistory
  private let windows: WindowRuleHistory

  public init(versions: [ConfigVersion]) {
    self.versions = versions.sorted { $0.version < $1.version }
    let counted = self.versions.filter { !$0.undone }.map { FromDay(startDay: $0.appliesFrom, value: $0.document) }
    settings = SettingsHistory(versions: counted.map { FromDay(startDay: $0.startDay, value: $0.value.settings) })
    terms = TermsHistory(versions: counted)
    folders = FolderHistory(versions: counted)
    windows = WindowRuleHistory(versions: counted)
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(versions: try container.decode([ConfigVersion].self, forKey: .versions))
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(versions, forKey: .versions)
  }

  /// Everything else is calculated from the versions.
  public static func == (left: ConfigHistory, right: ConfigHistory) -> Bool {
    left.versions == right.versions
  }

  /// The latest version that is not undone; nil when none is stored or every one is undone.
  public var inForce: ConfigVersion? {
    versions.last { !$0.undone }
  }

  /// The document of `inForce`; `Config.empty` when there is none.
  public var current: ConfigDocument {
    inForce?.document ?? Config.empty
  }

  /// Whether the text in force is the one the app writes for an empty configuration.
  public var hasStarterText: Bool {
    guard let inForce else { return true }
    return inForce.origin == .app && inForce.document == Config.empty
  }

  /// The rule of the longest path with one on that day; nil when there is none.
  public func rule(folder: String, on day: LocalDay) -> FolderRule? {
    folders.rule(folder: folder, on: day)
  }

  /// The client of a window on that day: a document's folder rule, else a site rule, else an app rule, else nobody.
  /// Only a window that is shown can match a rule.
  public func decision(window: WindowFront, on day: LocalDay) -> WindowDecision {
    guard case .shown(let shown) = window else { return WindowDecision(target: .unassigned, rule: .none) }
    let folder = shown.document.flatMap { rule(folder: $0, on: day) }
    if let folder { return WindowDecision(target: folder.target, rule: .folder(path: folder.path)) }
    let site = shown.address.flatMap { windows.decision(address: $0, on: day) }
    return site ?? windows.decision(app: shown.app, on: day) ?? WindowDecision(target: .unassigned, rule: .none)
  }

  /// The latest version that is not undone and changed any value, with its changes. nil when there is none.
  public var latestChange: (version: ConfigVersion, changes: [ConfigChange])? {
    // Most versions can be of comments only, and comparing is far quicker than listing the changes.
    countedWithEarlier.reversed().lazy
      .filter { $0.document != $1 }
      .map { (version: $0, changes: Config.changes(from: $1, to: $0.document)) }
      .first { !$0.changes.isEmpty }
  }

  /// Each version that is not undone with the document its changes are against: that of the one before it that is not
  /// undone, and `Config.empty` when there is none.
  var countedWithEarlier: [(version: ConfigVersion, earlier: ConfigDocument)] {
    let counted = versions.filter { !$0.undone }
    return zip(counted, [Config.empty] + counted.map(\.document)).map { (version: $0, earlier: $1) }
  }

  /// The target of the longest path with a rule on that day; `.unassigned` when there is none.
  public func target(folder: String, on day: LocalDay) -> Target {
    rule(folder: folder, on: day)?.target ?? .unassigned
  }

  /// The history with one more version on top, for a preview.
  public func adding(_ document: ConfigDocument, appliesFrom: LocalDay) -> ConfigHistory {
    let last = versions.last
    let version = ConfigVersion(
      version: (last?.version ?? 0) + 1, document: document, origin: .app, acceptedAt: last?.acceptedAt ?? 0,
      appliesFrom: appliesFrom, undone: false)
    return ConfigHistory(versions: versions + [version])
  }

  /// The history after `latestChange` was given another start day, for a preview. Versions above it changed no value, so
  /// they stay. The same history when there is no change.
  public func movingLatestChange(to day: LocalDay) -> ConfigHistory {
    guard let latest = latestChange?.version.version else { return self }
    return replacing { $0.version == latest ? $0.with(appliesFrom: day) : $0 }
  }

  /// The history as if `latestChange` had never been accepted, for its effect. The versions above it carry its values, so
  /// they are left out too. The same history when there is no change.
  public func withoutLatestChange() -> ConfigHistory {
    guard let latest = latestChange?.version.version else { return self }
    return undoing(from: latest)
  }

  public func versionsToUndo(from version: Int) -> [Int] {
    versions.filter { $0.version >= version && !$0.undone }.map(\.version)
  }

  func undoing(from version: Int) -> ConfigHistory {
    let undone = Set(versionsToUndo(from: version))
    return replacing { undone.contains($0.version) ? $0.with(undone: true) : $0 }
  }

  private func replacing(_ change: (ConfigVersion) -> ConfigVersion) -> ConfigHistory {
    ConfigHistory(versions: versions.map(change))
  }
}

extension ConfigVersion {
  fileprivate func with(appliesFrom: LocalDay? = nil, undone: Bool? = nil) -> ConfigVersion {
    ConfigVersion(
      version: version, document: document, origin: origin, acceptedAt: acceptedAt,
      appliesFrom: appliesFrom ?? self.appliesFrom, undone: undone ?? self.undone)
  }
}
