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
    case id, name, archived, terms, projects, folders
  }

  public let id: String
  public let name: String
  public let archived: Bool
  public let terms: BillingTerms
  public let projects: [ConfigProject]
  public let folders: [ConfigFolder]

  public init(
    id: String, name: String, archived: Bool, terms: BillingTerms, projects: [ConfigProject], folders: [ConfigFolder]
  ) {
    self.id = id
    self.name = name
    self.archived = archived
    self.terms = terms
    self.projects = projects
    self.folders = folders
  }
}

/// Stored as JSON. A stored document is never rewritten, so no key and no raw value in it, down to the terms of a
/// client, ever changes.
public struct ConfigDocument: Sendable, Equatable, Codable {
  private enum CodingKeys: String, CodingKey {
    case settings, clients, ignoredFolders, sharedFolders
  }

  public let settings: GlobalSettings
  public let clients: [ConfigClient]
  public let ignoredFolders: [String]
  public let sharedFolders: [ConfigSharedFolder]

  public init(
    settings: GlobalSettings, clients: [ConfigClient], ignoredFolders: [String], sharedFolders: [ConfigSharedFolder]
  ) {
    self.settings = settings
    self.clients = clients
    self.ignoredFolders = ignoredFolders
    self.sharedFolders = sharedFolders
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    settings = try container.decode(GlobalSettings.self, forKey: .settings)
    clients = try container.decode([ConfigClient].self, forKey: .clients)
    ignoredFolders = try container.decode([String].self, forKey: .ignoredFolders)
    sharedFolders =
      container.contains(.sharedFolders)
      ? try container.decode([ConfigSharedFolder].self, forKey: .sharedFolders) : []
  }
}

extension ConfigDocument {
  public func replacing(
    settings: GlobalSettings? = nil, clients: [ConfigClient]? = nil, ignoredFolders: [String]? = nil,
    sharedFolders: [ConfigSharedFolder]? = nil
  ) -> ConfigDocument {
    ConfigDocument(
      settings: settings ?? self.settings, clients: clients ?? self.clients,
      ignoredFolders: ignoredFolders ?? self.ignoredFolders, sharedFolders: sharedFolders ?? self.sharedFolders)
  }
}

extension ConfigClient {
  /// A client with another id is another client, so the id is never replaced.
  public func replacing(
    name: String? = nil, archived: Bool? = nil, terms: BillingTerms? = nil, projects: [ConfigProject]? = nil,
    folders: [ConfigFolder]? = nil
  ) -> ConfigClient {
    ConfigClient(
      id: id, name: name ?? self.name, archived: archived ?? self.archived, terms: terms ?? self.terms,
      projects: projects ?? self.projects, folders: folders ?? self.folders)
  }
}
