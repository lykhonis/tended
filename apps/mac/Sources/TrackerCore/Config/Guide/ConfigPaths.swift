/// The absolute paths of the four files of the configuration folder.
public struct ConfigPaths: Sendable, Equatable, Codable {
  public let config: String
  public let schema: String
  public let status: String
  public let guide: String

  public init(config: String, schema: String, status: String, guide: String) {
    self.config = config
    self.schema = schema
    self.status = status
    self.guide = guide
  }
}
