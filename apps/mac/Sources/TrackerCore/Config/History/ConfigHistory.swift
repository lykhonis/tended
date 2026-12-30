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

  public init(versions: [ConfigVersion]) {
    self.versions = versions.sorted { $0.version < $1.version }
    let counted = self.versions.filter { !$0.undone }.map { FromDay(startDay: $0.appliesFrom, value: $0.document) }
    settings = SettingsHistory(versions: counted.map { FromDay(startDay: $0.startDay, value: $0.value.settings) })
    terms = TermsHistory(versions: counted)
    folders = FolderHistory(versions: counted)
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

  /// The rule of the longest path with one on that day; nil when there is none.
  public func rule(folder: String, on day: LocalDay) -> FolderRule? {
    folders.rule(folder: folder, on: day)
  }

  /// The latest version that is not undone and changed any value, with its changes. nil when there is none.
  public var latestChange: (version: ConfigVersion, changes: [ConfigChange])? {
    let counted = versions.filter { !$0.undone }
    let earlier = [Config.empty] + counted.map(\.document)
    // Most versions can be of comments only, and comparing is far quicker than listing the changes.
    return zip(counted, earlier).reversed().lazy
      .filter { $0.document != $1 }
      .map { (version: $0, changes: Config.changes(from: $1, to: $0.document)) }
      .first { !$0.changes.isEmpty }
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

  /// The history as if the version were undone, for the effect of that version.
  public func without(version: Int) -> ConfigHistory {
    ConfigHistory(
      versions: versions.map { stored in
        guard stored.version == version else { return stored }
        return ConfigVersion(
          version: stored.version, document: stored.document, origin: stored.origin, acceptedAt: stored.acceptedAt,
          appliesFrom: stored.appliesFrom, undone: true)
      })
  }
}
