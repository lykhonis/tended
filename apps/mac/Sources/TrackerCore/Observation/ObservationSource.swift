public enum ObservationSource: String, Sendable, Codable, CaseIterable {
  case server = "opencode.server"
  case terminal = "opencode.tui"
  case historyImport = "opencode.import"
  case presence
  case manual
  case window
}
