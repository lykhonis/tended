/// What a source knows about a session. Each source gives the facts it has, and at least one.
public struct SessionFacts: Sendable, Equatable {
  public let directory: String?
  public let projectID: String?
  public let parentID: String?
  public let title: String?
  public let createdAt: Int64?

  public init(
    directory: String? = nil, projectID: String? = nil, parentID: String? = nil, title: String? = nil,
    createdAt: Int64? = nil
  ) {
    self.directory = directory
    self.projectID = projectID
    self.parentID = parentID
    self.title = title
    self.createdAt = createdAt
  }
}

extension SessionFacts: Codable {
  private enum CodingKeys: CodingKey {
    case directory, projectID, parentID, title, createdAt
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      directory: try container.decodeWhenPresent(String.self, forKey: .directory),
      projectID: try container.decodeWhenPresent(String.self, forKey: .projectID),
      parentID: try container.decodeWhenPresent(String.self, forKey: .parentID),
      title: try container.decodeWhenPresent(String.self, forKey: .title),
      createdAt: try container.decodeWhenPresent(Int64.self, forKey: .createdAt)
    )
  }
}
