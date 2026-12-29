public struct ConfigChange: Sendable, Equatable, Codable {
  public let path: String
  public let before: String?
  public let after: String?

  public init(path: String, before: String?, after: String?) {
    self.path = path
    self.before = before
    self.after = after
  }
}

public enum ConfigOrigin: String, Sendable, Equatable, Codable {
  case app, file
}

public struct ConfigVersion: Sendable, Equatable, Codable {
  public let version: Int
  public let document: ConfigDocument
  public let origin: ConfigOrigin
  public let acceptedAt: Int64
  /// The latest apply_from action, else the day of acceptance.
  public let appliesFrom: LocalDay
  public let undone: Bool

  public init(
    version: Int, document: ConfigDocument, origin: ConfigOrigin, acceptedAt: Int64, appliesFrom: LocalDay,
    undone: Bool
  ) {
    self.version = version
    self.document = document
    self.origin = origin
    self.acceptedAt = acceptedAt
    self.appliesFrom = appliesFrom
    self.undone = undone
  }
}

/// Identifiers named by corrections, pins and saved reports.
public struct ConfigReferences: Sendable, Equatable, Codable {
  public let clientIDs: Set<String>
  public let projectIDs: [String: Set<String>]

  public init(clientIDs: Set<String>, projectIDs: [String: Set<String>]) {
    self.clientIDs = clientIDs
    self.projectIDs = projectIDs
  }
}
