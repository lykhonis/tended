import TrackerSetup

struct SkillLine: Equatable {
  let state: String
  var detail: Explanation?

  var path: String? { detail?.folder }
}

extension SkillLine {
  init(_ found: Result<SkillState, any Error>) {
    switch found {
    case .success(.notInstalled): self.init(state: "Not installed")
    case .success(.outdated): self.init(state: "Outdated")
    case .success(.damaged): self.init(state: "Damaged")
    case .success(.installed): self.init(state: "Installed")
    case .success(.placeTaken(let path)):
      self.init(
        state: "Folder in use",
        detail: Explanation(text: Explanation.placeInUse, folder: path))
    case .failure(let error): self.init(state: "Not checked", detail: .of(error))
    }
  }
}

struct SkillConfirmation: Equatable {
  let plan: InstallPlan

  private var leavesSkillOut: Bool { plan.skill == nil }

  var title: String { leavesSkillOut ? "Install the plugin?" : "Install the skill?" }

  var change: String {
    leavesSkillOut
      ? "This puts the plugin into opencode’s configuration."
      : "This puts the skill and the plugin into opencode’s configuration."
  }

  var note: String {
    leavesSkillOut
      ? "Another folder is in the place of the skill, so the skill is left out."
      : "An agent that reads the configuration sends client names, rates, folder paths, and site and app rules "
        + "to its model provider."
  }

  var replacement: String? {
    switch (plan.replacesPlugin, plan.skill?.isReplacement ?? false) {
    case (true, true): "The plugin and the skill are replaced; changes in their folders are lost."
    case (true, false): "The plugin is replaced; changes in its folder are lost."
    case (false, true): "The skill is replaced; changes in its folder are lost."
    case (false, false): nil
    }
  }

  var files: [PlanLine] {
    let ofSkill = plan.skill?.paths.filter { !plan.paths.contains($0) } ?? []
    return PlanLine.lines(
      for: InstallPlan(
        pluginFolder: plan.pluginFolder, paths: plan.paths + ofSkill, replacesPlugin: plan.replacesPlugin))
  }
}
