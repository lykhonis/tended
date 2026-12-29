public enum Target: Sendable, Equatable, Codable {
  case client(clientID: String, projectID: String?)
  case ignored
  case unassigned
}
