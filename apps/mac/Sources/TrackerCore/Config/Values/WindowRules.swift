public struct SitePattern: Sendable, Equatable, Codable {
  private enum CodingKeys: String, CodingKey {
    case host, port, path
  }

  public let host: String
  public let port: Int?
  public let path: String?

  public init(host: String, port: Int?, path: String?) {
    self.host = host
    self.port = port
    self.path = path
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    host = try container.decode(String.self, forKey: .host)
    port = try container.decode(Int?.self, forKey: .port)
    path = try container.decode(String?.self, forKey: .path)
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(host, forKey: .host)
    try container.encode(port, forKey: .port)
    try container.encode(path, forKey: .path)
  }

  public var text: String {
    host + (port.map { ":\($0)" } ?? "") + (path ?? "")
  }
}

public struct ConfigSite: Sendable, Equatable, Codable {
  private enum CodingKeys: String, CodingKey {
    case site, projectID
  }

  public let site: SitePattern
  public let projectID: String?

  public init(site: SitePattern, projectID: String?) {
    self.site = site
    self.projectID = projectID
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    site = try container.decode(SitePattern.self, forKey: .site)
    projectID = try container.decode(String?.self, forKey: .projectID)
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(site, forKey: .site)
    try container.encode(projectID, forKey: .projectID)
  }
}

public struct ConfigApp: Sendable, Equatable, Codable {
  private enum CodingKeys: String, CodingKey {
    case bundleID, projectID
  }

  public let bundleID: String
  public let projectID: String?

  public init(bundleID: String, projectID: String?) {
    self.bundleID = bundleID
    self.projectID = projectID
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    bundleID = try container.decode(String.self, forKey: .bundleID)
    projectID = try container.decode(String?.self, forKey: .projectID)
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(bundleID, forKey: .bundleID)
    try container.encode(projectID, forKey: .projectID)
  }
}
