public enum SkillState: Sendable, Equatable {
  case notInstalled
  case placeTaken(path: String)
  case damaged
  case outdated
  case installed
}
