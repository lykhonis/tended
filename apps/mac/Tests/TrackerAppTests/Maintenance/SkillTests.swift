import Testing
import TrackerCore
import TrackerSetup

@testable import TrackerApp

@MainActor @Suite struct SkillTests {
  private nonisolated static let place = "/config/skills/tended-dev"

  @Test(arguments: [
    (SkillState.notInstalled, "Not installed", true), (.outdated, "Outdated", true), (.damaged, "Damaged", true),
    (.installed, "Installed", false), (.placeTaken(path: place), "Folder in use", false),
  ])
  func eachStateHasItsWordAndOffersAnInstallWhereItHelps(state: SkillState, word: String, offers: Bool) async {
    let bench = MaintenanceBench(skill: state)
    #expect(bench.skill.line == nil && !bench.skill.canInstall)
    await bench.skill.look()
    #expect(bench.skill.line?.state == word)
    #expect(bench.skill.canInstall == offers)
    #expect(bench.skills.calls == [.state(bench.services.skillBody)])
  }

  @Test func aTakenPlaceIsNamedWithItsPath() async {
    let bench = MaintenanceBench(skill: .placeTaken(path: Self.place))
    await bench.skill.look()
    #expect(bench.skill.line?.detail?.folder == Self.place)
    #expect(bench.skill.line?.path == Self.place)
  }

  @Test func aCurrentSkillIsOneLineWithoutAPath() async {
    let bench = MaintenanceBench(skill: .installed)
    await bench.skill.look()
    #expect(bench.skill.line == SkillLine(state: "Installed"))
  }

  @Test func aStateThatCannotBeReadSaysWhyAndOffersNoInstall() async {
    let bench = MaintenanceBench()
    bench.skills.state.value = .failure(.busy)
    await bench.skill.look()
    #expect(bench.skill.line == SkillLine(state: "Not checked", detail: .of(InstallError.busy)))
    #expect(!bench.skill.canInstall)
  }

  @Test func confirmingInstallsExactlyThePlanThatWasShown() async {
    let bench = MaintenanceBench(plugin: .notInstalled)
    await bench.skill.look()
    await bench.skill.prepareInstall()
    #expect(bench.skill.confirmation == SkillConfirmation(plan: FakeSkills.plan))
    #expect(
      bench.skill.confirmation?.note
        == "An agent that reads the configuration sends client names, rates, folder paths, and site and app rules "
        + "to its model provider.")
    #expect(bench.skill.confirmation?.title == "Install the skill?")
    #expect(bench.skills.calls.last == .plan(bench.services.skillBody))
    #expect(bench.health.installer.calls.isEmpty)

    bench.skills.planned.value = .success(FakeInstaller.samplePlan)
    bench.skills.state.value = .success(.installed)
    await bench.skill.confirmInstall()
    #expect(bench.health.installer.calls == [.install(FakeSkills.plan), .check])
    #expect(bench.skill.confirmation == nil)
    #expect(bench.skill.line?.state == "Installed")
    #expect(bench.health.model.status == .known(.recording))
  }

  @Test func theFilesOfThePluginAndOfTheSkillAreShownOnceEach() {
    let skill = InstallPlan.Skill(
      folder: "/config/skills/a", paths: ["/config", "/config/skills"], body: "", isReplacement: false)
    let plan = InstallPlan(
      pluginFolder: "/config/plugins/a", paths: ["/config", "/config/plugins"], skill: skill, replacesPlugin: false)
    #expect(SkillConfirmation(plan: plan).files.map(\.path) == ["/config", "/config/plugins", "/config/skills"])
  }

  @Test func aPlanWithoutTheSkillSaysSoAndInstallsThePlugin() async {
    let bench = MaintenanceBench(plugin: .notInstalled)
    await bench.skill.look()
    bench.skills.planned.value = .success(FakeInstaller.samplePlan)
    bench.skills.state.value = .success(.placeTaken(path: Self.place))
    await bench.skill.prepareInstall()
    #expect(bench.skill.confirmation?.title == "Install the plugin?")
    #expect(bench.skill.confirmation?.note.contains("place of the skill") == true)
    #expect(bench.skill.confirmation?.note.contains("model provider") == false)
    #expect(bench.skill.line?.path == Self.place)
    await bench.skill.confirmInstall()
    #expect(bench.health.installer.calls.first == .install(FakeInstaller.samplePlan))
  }

  @Test func aFailedInstallShowsItsErrorAndCanBeRetried() async {
    let bench = MaintenanceBench(plugin: .notInstalled)
    bench.health.installer.set {
      $0.check = .success(.notInstalled)
      $0.install = .failure(InstallError.planChanged)
    }
    await bench.skill.look()
    await bench.skill.prepareInstall()
    await bench.skill.confirmInstall()
    #expect(bench.skill.banner?.explanation == .of(InstallError.planChanged))
    #expect(bench.skill.confirmation == nil && bench.skill.canInstall)

    bench.health.installer.set { $0.install = .success(.installed) }
    await bench.skill.prepareInstall()
    #expect(bench.skill.banner == nil)
    await bench.skill.confirmInstall()
    #expect(bench.skill.banner == nil)
    #expect(bench.health.installer.calls.count { $0 == .install(FakeSkills.plan) } == 2)
  }

  @Test func aPlanThatFailsShowsItsErrorAndAsksNothing() async {
    let bench = MaintenanceBench()
    await bench.skill.look()
    bench.skills.planned.value = .failure(.busy)
    await bench.skill.prepareInstall()
    #expect(bench.skill.confirmation == nil)
    #expect(bench.skill.banner?.explanation == .of(InstallError.busy))
    bench.skill.dismissBanner()
    #expect(bench.skill.banner == nil)
  }

  @Test func withoutAConfirmationNothingIsInstalled() async {
    let bench = MaintenanceBench()
    await bench.skill.look()
    await bench.skill.confirmInstall()
    await bench.skill.prepareInstall()
    bench.skill.cancelInstall()
    await bench.skill.confirmInstall()
    #expect(bench.health.installer.calls.isEmpty)
  }

  @Test func twoClicksInstallOnce() async {
    let bench = MaintenanceBench()
    await bench.skill.look()
    await bench.skill.prepareInstall()
    async let first: Void = bench.skill.confirmInstall()
    async let second: Void = bench.skill.confirmInstall()
    _ = await (first, second)
    #expect(bench.health.installer.calls.count { $0 == .install(FakeSkills.plan) } == 1)
  }

  @Test(arguments: [SkillState.installed, .placeTaken(path: place)])
  func whereNoInstallIsOfferedNoneIsPrepared(state: SkillState) async {
    let bench = MaintenanceBench(skill: state)
    await bench.skill.look()
    await bench.skill.prepareInstall()
    #expect(bench.skill.confirmation == nil)
    #expect(bench.skills.calls == [.state(bench.services.skillBody)])
  }

  @Test func aBuildThatMayNotChangeThePluginInstallsNoSkill() async {
    let bench = MaintenanceBench(canChangePlugin: false)
    await bench.skill.look()
    #expect(!bench.skill.canInstall)
    await bench.skill.prepareInstall()
    #expect(bench.skill.confirmation == nil && bench.health.installer.calls.isEmpty)
  }

  @Test func aRemovalRemovesOnceAndReadsTheStateAgain() async {
    let bench = MaintenanceBench(plugin: .notInstalled, skill: .damaged)
    await bench.health.model.check()
    await bench.skill.look()
    bench.skills.state.value = .success(.notInstalled)
    await bench.skill.remove()
    #expect(bench.health.installer.calls == [.check, .remove, .check])
    #expect(bench.skill.line?.state == "Not installed")
  }

  @Test func whileThePluginChangesNoSkillIsInstalled() async {
    let bench = MaintenanceBench(plugin: .damaged)
    await bench.health.model.check()
    await bench.skill.look()
    bench.health.installer.set { $0.planIsHeld = true }
    let repair = Task { await bench.health.model.prepareInstall() }
    await until { bench.health.model.isChangingPlugin }
    #expect(bench.skill.offersInstall && !bench.skill.canInstall)
    await bench.skill.prepareInstall()
    #expect(!bench.skills.calls.contains(.plan(bench.services.skillBody)))
    bench.health.installer.set { $0.planIsHeld = false }
    await repair.value
    #expect(bench.skill.canInstall)
  }

  @Test func whileTheSkillChangesThePluginIsNotChanged() async {
    let bench = MaintenanceBench(plugin: .damaged)
    await bench.health.model.check()
    await bench.skill.look()
    bench.skills.isHeld.value = true
    let install = Task { await bench.skill.prepareInstall() }
    await until { bench.skill.isChanging }
    #expect(bench.health.model.isChangingPlugin)
    await bench.health.model.prepareInstall()
    await bench.skill.remove()
    #expect(bench.health.model.confirmation == nil && bench.health.installer.calls == [.check])
    #expect(bench.health.model.status == .known(.plugin(.damaged)))
    bench.skills.isHeld.value = false
    await install.value
    #expect(!bench.health.model.isChangingPlugin && bench.skill.confirmation != nil)
  }

  @Test func aSlowCheckIsCancelledFirstAndMadeAgain() async {
    let bench = MaintenanceBench()
    await bench.skill.look()
    bench.health.installer.set { $0.checkNeverEnds = true }
    let check = Task { await bench.health.model.check() }
    await until { bench.health.installer.calls == [.check] }
    bench.health.installer.set { $0.checkNeverEnds = false }
    bench.skills.isHeld.value = true
    let install = Task { await bench.skill.prepareInstall() }
    await until { bench.skills.calls.count == 2 }
    #expect(!bench.health.model.isChecking)
    bench.skills.isHeld.value = false
    await install.value
    #expect(bench.skill.confirmation != nil)
    await until { bench.health.model.status == .known(.recording) }
    #expect(bench.health.model.status == .known(.recording))
    check.cancel()
  }

  @Test(arguments: [true, false]) func aChangeIsOverOnlyWhenTheStateIsReadAndTheCheckHasStarted(isRemoval: Bool) async {
    let bench = MaintenanceBench(plugin: .damaged, skill: .damaged)
    await bench.health.model.check()
    await bench.skill.look()
    await bench.skill.prepareInstall()
    let reads = bench.skills.calls.count
    bench.skills.stateIsHeld.value = true
    let change = Task { isRemoval ? await bench.skill.remove() : await bench.skill.confirmInstall() }
    await until { bench.skills.calls.count > reads }
    #expect(bench.health.model.isChangingPlugin && !bench.skill.canInstall)
    bench.skills.isHeld.value = true
    let other = Task { await bench.skill.prepareInstall() }
    try? await Task.sleep(for: .milliseconds(30))
    bench.skills.stateIsHeld.value = false
    await change.value
    bench.skills.isHeld.value = false
    await other.value
    bench.skill.cancelInstall()
    #expect(bench.health.model.status == .known(isRemoval ? .plugin(.notInstalled) : .recording))
    #expect(!bench.health.model.isChangingPlugin)
  }

  @Test func anErrorGoesAwayWithARemoval() async {
    let bench = await benchWithAnError(.busy)
    await bench.health.model.check()
    await bench.skill.remove()
    #expect(bench.skill.banner == nil)
  }

  @Test func anErrorIsGoneWhileTheCheckAfterARemovalStillRuns() async {
    let bench = await benchWithAnError(.busy)
    bench.health.installer.set { $0.checkIsHeld = true }
    let removal = Task { await bench.skill.remove() }
    await until { bench.health.model.isChecking && !bench.health.model.banners.isEmpty }
    #expect(bench.health.model.banners.first?.isError == false && bench.skill.banner == nil)
    bench.health.installer.set { $0.checkIsHeld = false }
    await removal.value
  }

  @Test func anErrorStaysWhenTheRemovalIsRefused() async {
    let bench = await benchWithAnError(.busy)
    bench.health.installer.set {
      $0.check = .success(.damaged)
      $0.planIsHeld = true
    }
    await bench.health.model.check()
    let repair = Task { await bench.health.model.prepareInstall() }
    await until { bench.health.model.isChangingPlugin }
    await bench.skill.remove()
    #expect(bench.skill.banner != nil && !bench.health.installer.calls.contains(.remove))
    bench.health.installer.set { $0.planIsHeld = false }
    await repair.value
  }

  @Test func anErrorGoesAwayWhenTheStateIsAnotherOne() async {
    let bench = await benchWithAnError(.foreignFolder, leaves: .placeTaken(path: Self.place))
    #expect(bench.skill.banner != nil)
    await bench.skill.look()
    #expect(bench.skill.banner != nil)
    bench.skills.state.value = .failure(.busy)
    await bench.skill.look()
    #expect(bench.skill.banner != nil)
    bench.skills.state.value = .success(.notInstalled)
    await bench.skill.look()
    #expect(bench.skill.banner == nil)
  }

  @Test func theErrorOfAPlanGoesAwayWhenTheStateIsAnotherOne() async {
    let bench = MaintenanceBench()
    await bench.skill.look()
    bench.skills.planned.value = .failure(.busy)
    await bench.skill.prepareInstall()
    await bench.skill.look()
    #expect(bench.skill.banner != nil)
    bench.skills.state.value = .success(.installed)
    await bench.skill.look()
    #expect(bench.skill.banner == nil)
  }

  private func benchWithAnError(_ error: InstallError, leaves state: SkillState = .notInstalled) async
    -> MaintenanceBench
  {
    let bench = MaintenanceBench()
    await bench.skill.look()
    await bench.skill.prepareInstall()
    bench.health.installer.set { $0.install = .failure(error) }
    bench.skills.state.value = .success(state)
    await bench.skill.confirmInstall()
    #expect(bench.skill.banner?.explanation == .of(error))
    return bench
  }

  @Test(arguments: [
    (false, false, nil), (true, false, "The plugin is replaced; changes in its folder are lost."),
    (false, true, "The skill is replaced; changes in its folder are lost."),
    (true, true, "The plugin and the skill are replaced; changes in their folders are lost."),
  ])
  func theSheetSaysWhatIsReplaced(plugin: Bool, skill: Bool, sentence: String?) {
    let plan = InstallPlan(
      pluginFolder: "/a", paths: [], skill: .init(folder: "/b", paths: [], body: "", isReplacement: skill),
      replacesPlugin: plugin)
    #expect(SkillConfirmation(plan: plan).replacement == sentence)
  }

  @Test func theErrorsOfAnInstallFitThePluginAndTheSkill() {
    for error in [InstallError.foreignFolder, .foreignFolderKept(path: "/kept")] {
      let text = Explanation.of(error).text
      #expect(text.contains("plugin") && text.contains("skill"))
    }
  }
}
