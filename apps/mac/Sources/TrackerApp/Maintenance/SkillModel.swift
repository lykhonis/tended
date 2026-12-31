import Observation
import TrackerSetup

@MainActor @Observable
final class SkillModel {
  private(set) var confirmation: SkillConfirmation?
  private(set) var isChanging = false
  private(set) var banner: Banner?
  @ObservationIgnored private var stateOfBanner: SkillState?

  private var found: Result<SkillState, any Error>?

  private let services: AppServices
  private let health: HealthModel
  private let canChangePlugin: Bool
  private let reads = OneByOne()

  init(services: AppServices, health: HealthModel, canChangePlugin: Bool) {
    self.services = services
    self.health = health
    self.canChangePlugin = canChangePlugin
  }

  var state: SkillState? { try? found?.get() }
  var line: SkillLine? { found.map { SkillLine($0) } }

  var offersInstall: Bool {
    guard canChangePlugin else { return false }
    return switch state {
    case .notInstalled, .outdated, .damaged: true
    case .installed, .placeTaken, nil: false
    }
  }

  var canInstall: Bool { offersInstall && !health.isChangingPlugin }

  func look() async {
    await reads.run { [self] in
      do {
        found = .success(try await services.skills.skillState(body: services.skillBody))
      } catch {
        found = .failure(error)
      }
      if let state, let stateOfBanner, state != stateOfBanner { dismissBanner() }
    }
  }

  func prepareInstall() async {
    guard canInstall else { return }
    await change(checksAnew: false) {
      let plan = try await services.skills.plan(skillBody: services.skillBody)
      if plan.skill == nil { await look() }
      confirmation = SkillConfirmation(plan: plan)
    }
  }

  func cancelInstall() {
    if !isChanging { confirmation = nil }
  }

  func confirmInstall() async {
    guard let plan = confirmation?.plan, !health.isChangingPlugin else { return }
    await change(checksAnew: true, settle: look) { try await services.installer.install(plan) }
    confirmation = nil
    await health.check()
  }

  func remove() async {
    await health.remove(skill: state) {
      await look()
      dismissBanner()
    }
  }

  func dismissBanner() { (banner, stateOfBanner) = (nil, nil) }

  private func change(
    checksAnew: Bool, settle: () async -> Void = {}, _ change: () async throws -> Void
  ) async {
    isChanging = true
    defer { isChanging = false }
    dismissBanner()
    guard case .failed(let error) = await health.change(checksAnew: checksAnew, settle: settle, change) else { return }
    banner = Banner(
      explanation: .of(error, otherwise: "The skill could not be installed."), isError: true, canDismiss: true)
    stateOfBanner = state
  }
}
