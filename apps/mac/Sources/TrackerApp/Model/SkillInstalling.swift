import TrackerSetup

public protocol SkillInstalling: Sendable {
  func plan(skillBody: String?) async throws -> InstallPlan
  func skillState(body: String) async throws -> SkillState
}

extension PluginInstaller: SkillInstalling {}
