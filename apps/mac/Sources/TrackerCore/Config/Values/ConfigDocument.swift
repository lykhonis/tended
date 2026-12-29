public struct ConfigProject: Sendable, Equatable, Codable {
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
  /// The keys of stored documents. A stored document is never rewritten, so they never change.
  private enum CodingKeys: String, CodingKey {
    case path = "path"
    case projectID = "projectID"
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

public struct ConfigClient: Sendable, Equatable, Codable {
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

public struct ConfigDocument: Sendable, Equatable, Codable {
  public let settings: GlobalSettings
  public let clients: [ConfigClient]
  public let ignoredFolders: [String]

  public init(settings: GlobalSettings, clients: [ConfigClient], ignoredFolders: [String]) {
    self.settings = settings
    self.clients = clients
    self.ignoredFolders = ignoredFolders
  }
}
