public enum ObservationSource: String, Sendable, Codable {
  case server = "opencode.server"
  case terminal = "opencode.tui"
  case historyImport = "opencode.import"
  case presence
  case manual
}
