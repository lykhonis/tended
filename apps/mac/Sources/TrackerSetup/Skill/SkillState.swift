/// What the installer finds in the place of the skill.
public enum SkillState: Sendable, Equatable {
  /// There is nothing, a damaged folder of ours, which an install replaces, or something that is not ours.
  case notInstalled
  /// The skill is not the one the app would install now.
  case outdated
  case installed
}
