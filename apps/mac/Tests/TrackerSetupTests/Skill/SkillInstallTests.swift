import Foundation
import Testing
import TrackerCore
import TrackerSetup

@Suite struct SkillInstallTests {
  private let bench: SetupBench

  init() throws {
    bench = try SetupBench()
  }

  // MARK: The plan

  @Test func aPlanWithABodyMarksWhatIsTheSkills() async throws {
    let before = try bench.everything()
    let without = try await bench.installer().plan()
    let plan = try await bench.installer().plan(skillBody: SetupBench.skillBody)
    #expect(plan.pluginFolder == without.pluginFolder && plan.paths == without.paths)
    let skill = try #require(plan.skill)
    #expect(skill.folder == bench.skill)
    #expect(skill.body == SetupBench.skillBody)
    #expect(skill.paths == [bench.skills, bench.skill, "\(bench.skill)/SKILL.md", "\(bench.skill)/install.json"])
    #expect(try bench.everything() == before)
  }

  @Test func aPlanNamesWhatItReplaces() async throws {
    func replaced() async throws -> [Bool?] {
      let plan = try await bench.installer().plan(skillBody: SetupBench.skillBody)
      return [plan.replacesPlugin, plan.skill?.isReplacement]
    }
    #expect(try await replaced() == [false, false])
    try await bench.install()
    #expect(try await replaced() == [true, false])
    try await bench.installWithSkill("an older guide")
    #expect(try await replaced() == [true, true])
    try FileManager.default.removeItem(atPath: "\(bench.skill)/SKILL.md")
    try FileManager.default.removeItem(atPath: bench.installed)
    #expect(try await replaced() == [false, true])
  }

  @Test func aPlanWithoutABodyIsThatOfThePluginAlone() async throws {
    let plan = try await bench.installer().plan()
    #expect(plan == InstallPlan(pluginFolder: bench.installed, paths: plan.paths, replacesPlugin: false))
    #expect(try await bench.installer().plan(skillBody: nil) == plan)
    #expect(!plan.paths.contains { $0.hasPrefix(bench.skills) })
  }

  @Test func anInstallCreatesWhatThePlanNamesAndNothingElse() async throws {
    let before = try bench.everything()
    let plan = try await bench.installer().plan(skillBody: SetupBench.skillBody)
    try await bench.installer().install(plan)
    let created = try bench.everything().names.subtracting(before.names)
    #expect(try Set(created.map { "\(bench.root)/\($0)" }) == Set(plan.paths + #require(plan.skill).paths))
  }

  @Test func aSkillFolderThatWasNotInThePlanIsNotCreated() async throws {
    let plan = try await bench.installer().plan(skillBody: SetupBench.skillBody)
    let skill = try #require(plan.skill)
    let before = try bench.everything()
    for paths in [[], Array(skill.paths.dropLast())] {
      let other = InstallPlan(
        pluginFolder: plan.pluginFolder, paths: plan.paths,
        skill: .init(folder: skill.folder, paths: paths, body: skill.body, isReplacement: false),
        replacesPlugin: false)
      await #expect(throws: InstallError.planChanged) { try await bench.installer().install(other) }
    }
    #expect(try bench.everything() == before)
  }

  // MARK: Install and remove

  @Test func anInstallAddsOnlyTheTwoFoldersAndRemoveTakesBothAway() async throws {
    try bench.write("\(bench.skills)/other/SKILL.md", "---\nname: other\n---\n")
    let before = try bench.configuration()
    try await bench.installWithSkill()
    let after = try bench.configuration()
    #expect(after.leavingOut(bench.installedName).leavingOut(bench.skillName) == before)
    #expect(after.only(bench.installedName).names.isSuperset(of: SetupBench.pluginFiles))
    #expect(after.only(bench.skillName).names == ["SKILL.md", "install.json"])
    try await bench.installer().remove()
    #expect(try bench.configuration() == before)
  }

  @Test func anInstallWithoutABodyCreatesOnlyThePluginFolder() async throws {
    let before = try bench.configuration()
    try await bench.install()
    #expect(try bench.configuration().leavingOut(bench.installedName) == before)
  }

  @Test func anInstallWithoutABodyLeavesAnInstalledSkill() async throws {
    try await bench.installWithSkill()
    let before = try bench.configuration()
    try await bench.install()
    #expect(try bench.configuration() == before)
  }

  @Test func withThePluginInstalledOnlyTheSkillFolderIsAdded() async throws {
    try await bench.install()
    let before = try bench.configuration()
    try await bench.installWithSkill()
    let after = try bench.configuration()
    #expect(after.leavingOut(bench.skillName).leavingOut("skills") == before)
    #expect(after.only(bench.skillName).names == ["SKILL.md", "install.json"])
  }

  @Test func aSkillWithoutThePluginIsRemoved() async throws {
    try await bench.installWithSkill()
    try FileManager.default.removeItem(atPath: bench.installed)
    try await bench.installer().remove()
    #expect(!bench.exists(bench.skill))
  }

  // MARK: The content

  @Test(arguments: [SetupBench.skillBody, "", "---\nname: other\n---\r\nno last line end"])
  func theSkillHoldsItsFrontMatterAndThenTheBody(body: String) async throws {
    try await bench.installWithSkill(body)
    let expected = """
      ---
      name: Tended Dev configuration
      description: "Read or change the Tended Dev time tracking configuration: clients, projects, folder rules, rates and limits."
      ---

      """
    #expect(try Data(contentsOf: URL(filePath: "\(bench.skill)/SKILL.md")) == Data((expected + body).utf8))
    #expect(
      try String(contentsOfFile: "\(bench.skill)/install.json", encoding: .utf8) == """
        {
          "skill" : "tended-dev"
        }
        """)
    #expect(try await bench.installer().skillState(body: body) == .installed)
  }

  @Test func theSkillIsForTheOwnerOnly() async throws {
    try await bench.installWithSkill()
    let entries = try bench.configuration().entries
    #expect(entries["skills"]?.permissions == 0o700)
    #expect(entries[bench.skillName]?.permissions == 0o700)
    for file in ["SKILL.md", "install.json"] { #expect(entries["\(bench.skillName)/\(file)"]?.permissions == 0o600) }
  }

  // MARK: The state

  @Test func theStateFollowsTheBodyAndTheFile() async throws {
    let installer = bench.installer()
    #expect(try await installer.skillState(body: SetupBench.skillBody) == .notInstalled)
    try await bench.installWithSkill()
    let current = try bench.configuration()
    #expect(try await installer.skillState(body: SetupBench.skillBody) == .installed)
    let other = SetupBench.skillBody.replacing("Sample", with: "sample")
    #expect(try await installer.skillState(body: other) == .outdated)

    let file = "\(bench.skill)/SKILL.md"
    try bench.write(file, String(contentsOfFile: file, encoding: .utf8) + " ")
    #expect(try await installer.skillState(body: SetupBench.skillBody) == .outdated)
    try bench.write("\(bench.skill)/notes.md", "")
    try await bench.installWithSkill()
    #expect(try bench.configuration() == current)
    #expect(try await installer.skillState(body: SetupBench.skillBody) == .installed)
    #expect(bench.opencode.calls.isEmpty)
  }

  @Test(arguments: [true, false], [true, false])
  func aRemovalSaysWhatItTookAway(plugin: Bool, isCurrent: Bool) async throws {
    try await bench.installWithSkill(isCurrent ? SetupBench.skillBody : "old\n")
    #expect(
      try await bench.installer().skillState(body: SetupBench.skillBody) == (isCurrent ? .installed : .outdated))
    if !plugin { try FileManager.default.removeItem(atPath: bench.installed) }
    #expect(
      try await bench.installer().remove()
        == RemovalResult(projectLeftInOpencode: nil, pluginRemoved: plugin, skillRemoved: true))
    #expect(!bench.exists(bench.installed) && !bench.exists(bench.skill))
  }

  @Test func theStateChangesNothing() async throws {
    let before = try bench.everything()
    _ = try await bench.installer().skillState(body: SetupBench.skillBody)
    #expect(try bench.everything() == before)
  }

  @Test func anOutdatedPluginDoesNotMakeTheSkillOutdated() async throws {
    try await bench.installWithSkill()
    try bench.write("\(bench.installed)/install.json", SetupBench.installFile(version: "0.0.9"))
    #expect(try await bench.installer().skillState(body: SetupBench.skillBody) == .installed)
    #expect(try await bench.installer().check() == .outdated)
  }
}
