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
  public let path: String
  public let projectID: String?

  public init(path: String, projectID: String?) {
    self.path = path
    self.projectID = projectID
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
