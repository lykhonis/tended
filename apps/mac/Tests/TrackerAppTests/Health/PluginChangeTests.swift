import Foundation
import Testing
import TrackerCore
import TrackerSetup

@testable import TrackerApp

@MainActor @Suite struct PluginChangeTests {
  @Test func confirmingInstallsExactlyThePlanThatWasShown() async {
    let bench = HealthBench(state: .notInstalled)
    await bench.model.check()
    await bench.model.prepareInstall()
    #expect(bench.model.confirmation == .init(action: .install, plan: FakeInstaller.samplePlan))
    #expect(bench.installer.calls == [.check, .plan])

    bench.installer.set {
      $0.plan = .success(InstallPlan(pluginFolder: "/other", paths: ["/other"], replacesPlugin: false))
    }
    await bench.model.confirmInstall()
    #expect(bench.installer.calls == [.check, .plan, .install(FakeInstaller.samplePlan), .check])
    #expect(bench.model.confirmation == nil)
    #expect(bench.model.status == .known(.recording))
  }

  @Test func withoutAConfirmationNothingIsInstalled() async {
    let bench = HealthBench(state: .notInstalled)
    await bench.model.check()
    await bench.model.confirmInstall()
    await bench.model.prepareInstall()
    bench.model.cancelInstall()
    await bench.model.confirmInstall()
    #expect(bench.model.confirmation == nil)
    #expect(bench.installer.calls == [.check, .plan])
  }

  @Test func aFailedInstallShowsItsErrorAndChecksAgain() async {
    let bench = HealthBench(state: .notInstalled)
    bench.installer.set { $0.install = .failure(InstallError.foreignFolderKept(path: "/kept/folder")) }
    await bench.model.check()
    await bench.model.prepareInstall()
    await bench.model.confirmInstall()
    #expect(bench.model.confirmation == nil)
    #expect(
      bench.model.banners.map(\.explanation) == [Explanation.of(InstallError.foreignFolderKept(path: "/kept/folder"))])
    #expect(bench.model.banners.first?.explanation.folder == "/kept/folder")
    #expect(bench.model.status == .known(.plugin(.notInstalled)))
    #expect(bench.installer.calls.last == .check)

    bench.model.dismissNotice()
    #expect(bench.model.banners.isEmpty)
  }

  @Test func aPlanThatFailsShowsItsErrorAndAsksNothing() async {
    let bench = HealthBench(state: .notInstalled)
    bench.installer.set { $0.plan = .failure(InstallError.busy) }
    await bench.model.check()
    await bench.model.prepareInstall()
    #expect(bench.model.confirmation == nil)
    #expect(bench.model.banners.map(\.explanation) == [Explanation.of(InstallError.busy)])
  }

  @Test func removingChecksAgainAndSaysWhatStaysInOpencode() async {
    let bench = HealthBench(state: .installed)
    bench.installer.set {
      $0.remove = .success(
        RemovalResult(projectLeftInOpencode: "/support/check", pluginRemoved: true, skillRemoved: false))
    }
    await bench.model.check()
    await bench.model.remove(skill: nil)
    #expect(bench.installer.calls == [.check, .remove, .check])
    #expect(bench.model.status == .known(.plugin(.notInstalled)))
    #expect(bench.model.banners.count == 1)
    #expect(bench.model.banners.first?.isError == false)
    #expect(bench.model.banners.first?.explanation.text.contains("opencode") == true)
  }

  @Test(arguments: [
    (true, true, "Plugin and skill removed. What was recorded stays."),
    (true, false, "Plugin removed. What was recorded stays."),
    (false, true, "Skill removed. What was recorded stays."),
    (false, false, "There was nothing to remove. What was recorded stays."),
  ])
  func theNoticeNamesWhatWasTakenAway(plugin: Bool, skill: Bool, notice: String) async {
    let bench = HealthBench(state: .installed)
    bench.installer.set {
      $0.remove = .success(
        RemovalResult(projectLeftInOpencode: nil, pluginRemoved: plugin, skillRemoved: skill))
    }
    await bench.model.check()
    await bench.model.remove(skill: .installed)
    #expect(bench.model.banners.map(\.explanation.text) == [notice])
  }

  private nonisolated static let ours: [SkillState] = [.installed, .outdated, .damaged]
  private nonisolated static let notOurs: [SkillState?] = [
    nil, .notInstalled, .placeTaken(path: "/config/skills/tended-dev"),
  ]

  @Test(arguments: ours) func aSkillOfOursIsRemovedAlsoWithoutThePlugin(skill: SkillState) async {
    let bench = HealthBench(state: .notInstalled)
    await bench.model.check()
    #expect(bench.model.canRemove(skill: skill))
    await bench.model.remove(skill: skill)
    #expect(bench.installer.calls == [.check, .remove, .check])
  }

  @Test(arguments: notOurs) func withoutAnythingOfOursNoRemovalIsOffered(skill: SkillState?) async {
    let bench = HealthBench(state: .notInstalled)
    await bench.model.check()
    #expect(!bench.model.canRemove(skill: skill))
    await bench.model.remove(skill: skill)
    #expect(bench.installer.calls == [.check])
  }

  @Test(arguments: ours + [.notInstalled, .placeTaken(path: "/config/skills/tended-dev")])
  func thePluginIsRemovedWhateverTheSkillIs(skill: SkillState) async {
    let bench = HealthBench(state: .installed)
    await bench.model.check()
    #expect(bench.model.canRemove(skill: skill))
  }

  @Test func besideAPluginThatIsNotOursNothingIsRemoved() async {
    let bench = HealthBench(state: .foreignFolder)
    #expect(!bench.model.canRemove(skill: .installed))
    await bench.model.check()
    #expect(!bench.model.canRemove(skill: .installed))
  }

  @Test func theQuestionOfARemovalNamesThePluginAndTheSkill() {
    #expect(HealthModel.Removal.title == "Remove plugin and skill")
    #expect(HealthModel.Removal.message.contains("plugin") && HealthModel.Removal.message.contains("skill"))
  }

  @Test func twoClicksRemoveOnce() async {
    let bench = HealthBench(state: .installed)
    await bench.model.check()
    async let first = bench.model.remove(skill: .installed)
    async let second = bench.model.remove(skill: .installed)
    _ = await (first, second)
    #expect(bench.installer.calls.count { $0 == .remove } == 1)
  }

  @Test func aFailedRemovalShowsItsError() async {
    let bench = HealthBench(state: .installed)
    bench.installer.set { $0.remove = .failure(InstallError.foreignFolder) }
    await bench.model.check()
    await bench.model.remove(skill: nil)
    #expect(bench.model.banners.map(\.explanation) == [Explanation.of(InstallError.foreignFolder)])
    #expect(bench.model.status == .known(.recording))
    #expect(bench.model.menuBarIndicator == .recording)

    bench.installer.set {
      $0.remove = .success(RemovalResult(projectLeftInOpencode: nil, pluginRemoved: true, skillRemoved: false))
    }
    await bench.model.remove(skill: nil)
    #expect(bench.model.banners.allSatisfy { !$0.isError })
  }

  @Test func aRemovalThatFailsForAnotherReasonHasWordsOfItsOwn() async {
    let bench = HealthBench(state: .installed)
    bench.installer.set { $0.remove = .failure(SampleError("disk full")) }
    await bench.model.check()
    await bench.model.remove(skill: .installed)
    #expect(
      bench.model.banners.map(\.explanation) == [
        Explanation(text: "The plugin or the skill could not be removed.", technical: "disk full")
      ])
  }

  @Test func aChangeDoesNotWaitForASlowCheck() async {
    let bench = HealthBench(state: .loadFailed(message: "no such export"))
    await bench.model.check()
    bench.installer.set { $0.checkNeverEnds = true }
    Task { await bench.model.check() }
    await until { bench.model.isChecking }
    bench.installer.set { $0.checkNeverEnds = false }
    await bench.model.remove(skill: nil)
    #expect(bench.model.status == .known(.plugin(.notInstalled)))
    #expect(bench.model.banners.allSatisfy { !$0.isError })
  }

  @Test func nothingIsChangedWhereTheBuildMayNot() async {
    for state in [PluginHealth.notInstalled, .installed] {
      let bench = HealthBench(canChangePlugin: false)
      bench.installer.set { $0.check = .success(state) }
      await bench.model.check()
      await bench.model.prepareInstall()
      await bench.model.remove(skill: nil)
      #expect(bench.model.pluginChangeRefusal != nil)
      #expect(bench.installer.calls == [.check])
    }
  }

  @Test func onlyADebugBuildOutsideTheSeparateOpencodeMayNotChangeThePlugin() {
    #expect(!BuildMode(isDebug: true, isInSandbox: false).canChangePlugin)
    #expect(BuildMode(isDebug: true, isInSandbox: true).canChangePlugin)
    #expect(BuildMode(isDebug: false, isInSandbox: false).canChangePlugin)
  }

  @Test func thePlanIsShownAsATreeWithEveryPath() {
    let lines = PlanLine.lines(for: FakeInstaller.samplePlan)
    #expect(lines.map(\.path) == FakeInstaller.samplePlan.paths)
    #expect(lines.map(\.name) == ["/config/plugins", "tended-dev", "install.json", "src", "index.ts"])
    #expect(lines.map(\.depth) == [0, 1, 2, 2, 3])
  }

  @Test func everyErrorOfAnInstallHasItsOwnText() {
    let errors: [InstallError] = [
      .foreignFolder, .foreignFolderKept(path: "/kept"), .busy, .otherVolume, .outsideSandbox, .planChanged,
      .unsupportedEntry(path: "/link"),
    ]
    #expect(Set(errors.map { Explanation.of($0).text }).count == errors.count)
    // A path is never in the text. It is a folder to show, or a technical detail.
    #expect(errors.allSatisfy { !Explanation.of($0).text.contains("/") })

    let failed = Explanation.of(OpencodeError.commandFailed(exitCode: 3, stderr: "no such command\n"))
    #expect(failed.technical == "Exit code 3. no such command")
    #expect(!failed.text.contains("no such command"))
    let unreadable = [RegistrationFault.mayNotBeRead, .notInKnownForm]
      .map { Explanation.of(OpencodeError.unreadableRegistration($0)) }
    #expect(unreadable.map(\.technical) == ["service.json may not be read.", "service.json is not in the known form."])
    let other = Explanation.of(SampleError("disk full"), otherwise: "It did not work.")
    #expect(other == Explanation(text: "It did not work.", technical: "disk full"))
  }
}
