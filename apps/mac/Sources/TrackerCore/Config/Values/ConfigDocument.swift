public struct ConfigProject: Sendable, Equatable, Codable {
  private enum CodingKeys: String, CodingKey {
    case id, name, archived
  }

  public let id: String
  public let name: String
  public let archived: Bool

  public init(id: String, name: String, archived: Bool) {
    self.id = id
    self.name = name
    self.archived = archived
  }
}

public struct ConfigFolder: Sendable, Equatable, Codable {
  private enum CodingKeys: String, CodingKey {
    case path, projectID
  }

  public let path: String
  public let projectID: String?

  public init(path: String, projectID: String?) {
    self.path = path
    self.projectID = projectID
  }

  /// Every key is needed: a missing one is an error, never a missing value.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    path = try container.decode(String.self, forKey: .path)
    projectID = try container.decode(String?.self, forKey: .projectID)
  }

  /// A missing value is written as null.
  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(path, forKey: .path)
    try container.encode(projectID, forKey: .projectID)
  }
}

public struct ConfigSharedFolder: Sendable, Equatable, Codable {
  public let path: String

  public init(path: String) {
    self.path = path
  }
}

public struct ConfigClient: Sendable, Equatable, Codable {
  private enum CodingKeys: String, CodingKey {
    case id, name, archived, terms, projects, folders, sites, apps
  }

  public let id: String
  public let name: String
  public let archived: Bool
  public let terms: BillingTerms
  public let projects: [ConfigProject]
  public let folders: [ConfigFolder]
  public let sites: [ConfigSite]
  public let apps: [ConfigApp]

  public init(
    id: String, name: String, archived: Bool, terms: BillingTerms, projects: [ConfigProject], folders: [ConfigFolder],
    sites: [ConfigSite] = [], apps: [ConfigApp] = []
  ) {
    self.id = id
    self.name = name
    self.archived = archived
    self.terms = terms
    self.projects = projects
    self.folders = folders
    self.sites = sites
    self.apps = apps
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(String.self, forKey: .id)
    name = try container.decode(String.self, forKey: .name)
    archived = try container.decode(Bool.self, forKey: .archived)
    terms = try container.decode(BillingTerms.self, forKey: .terms)
    projects = try container.decode([ConfigProject].self, forKey: .projects)
    folders = try container.decode([ConfigFolder].self, forKey: .folders)
    sites = try container.decodeWhenPresent([ConfigSite].self, forKey: .sites) ?? []
    apps = try container.decodeWhenPresent([ConfigApp].self, forKey: .apps) ?? []
  }
}

/// Stored as JSON. A stored document is never rewritten, so no key and no raw value in it, down to the terms of a
/// client, ever changes.
public struct ConfigDocument: Sendable, Equatable, Codable {
  private enum CodingKeys: String, CodingKey {
    case settings, clients, ignoredFolders, sharedFolders, ignoredSites, ignoredApps, capture
  }

  public let settings: GlobalSettings
  public let clients: [ConfigClient]
  public let ignoredFolders: [String]
  public let sharedFolders: [ConfigSharedFolder]
  public let ignoredSites: [SitePattern]
  public let ignoredApps: [String]
  public let capture: CaptureSettings

  public init(
    settings: GlobalSettings, clients: [ConfigClient], ignoredFolders: [String], sharedFolders: [ConfigSharedFolder],
    ignoredSites: [SitePattern] = [], ignoredApps: [String] = [], capture: CaptureSettings = .defaults
  ) {
    self.settings = settings
    self.clients = clients
    self.ignoredFolders = ignoredFolders
    self.sharedFolders = sharedFolders
    self.ignoredSites = ignoredSites
    self.ignoredApps = ignoredApps
    self.capture = capture
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    settings = try container.decode(GlobalSettings.self, forKey: .settings)
    clients = try container.decode([ConfigClient].self, forKey: .clients)
    ignoredFolders = try container.decode([String].self, forKey: .ignoredFolders)
    sharedFolders = try container.decodeWhenPresent([ConfigSharedFolder].self, forKey: .sharedFolders) ?? []
    ignoredSites = try container.decodeWhenPresent([SitePattern].self, forKey: .ignoredSites) ?? []
    ignoredApps = try container.decodeWhenPresent([String].self, forKey: .ignoredApps) ?? []
    capture = try container.decodeWhenPresent(CaptureSettings.self, forKey: .capture) ?? .defaults
  }
}

extension ConfigDocument {
  public func replacing(
    settings: GlobalSettings? = nil, clients: [ConfigClient]? = nil, ignoredFolders: [String]? = nil,
    sharedFolders: [ConfigSharedFolder]? = nil, ignoredSites: [SitePattern]? = nil, ignoredApps: [String]? = nil,
    capture: CaptureSettings? = nil
  ) -> ConfigDocument {
    ConfigDocument(
      settings: settings ?? self.settings, clients: clients ?? self.clients,
      ignoredFolders: ignoredFolders ?? self.ignoredFolders, sharedFolders: sharedFolders ?? self.sharedFolders,
      ignoredSites: ignoredSites ?? self.ignoredSites, ignoredApps: ignoredApps ?? self.ignoredApps,
      capture: capture ?? self.capture)
  }
}

extension ConfigClient {
  /// A client with another id is another client, so the id is never replaced.
  public func replacing(
    name: String? = nil, archived: Bool? = nil, terms: BillingTerms? = nil, projects: [ConfigProject]? = nil,
    folders: [ConfigFolder]? = nil, sites: [ConfigSite]? = nil, apps: [ConfigApp]? = nil
  ) -> ConfigClient {
    ConfigClient(
      id: id, name: name ?? self.name, archived: archived ?? self.archived, terms: terms ?? self.terms,
      projects: projects ?? self.projects, folders: folders ?? self.folders, sites: sites ?? self.sites,
      apps: apps ?? self.apps)
  }
}
