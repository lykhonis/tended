import Synchronization
import Testing

@testable import TrackerApp

private final class FakeLoginItem: LoginItemService {
  enum Call: Equatable { case status, register, unregister, openSettings }

  struct State {
    var status = LoginItemStatus.off
    var afterRegister = LoginItemStatus.on
    var error: SampleError?
    var calls: [Call] = []
  }

  let state = Mutex(State())

  var calls: [Call] { state.withLock { $0.calls } }

  func status() -> LoginItemStatus {
    state.withLock {
      $0.calls.append(.status)
      return $0.status
    }
  }

  func register() throws {
    try state.withLock {
      $0.calls.append(.register)
      if $0.afterRegister != .on || $0.error == nil { $0.status = $0.afterRegister }
      if let error = $0.error { throw error }
    }
  }

  func unregister() throws {
    try state.withLock {
      $0.calls.append(.unregister)
      if let error = $0.error { throw error }
      $0.status = .off
    }
  }

  func openSettings() { state.withLock { $0.calls.append(.openSettings) } }
}

@MainActor @Suite struct LoginItemTests {
  private let service = FakeLoginItem()
  private let model: LoginItemModel

  init() { model = LoginItemModel(service: service, isAvailable: true) }

  @Test func itIsOffAndRegistersNothingUntilTheOwnerTurnsItOn() async {
    #expect(!model.isOn)
    await model.refresh()
    #expect(!model.isOn)
    #expect(service.calls == [.status])
    await model.turn(on: true)
    #expect(model.isOn)
    #expect(service.calls.contains(.register))
    await model.turn(on: false)
    #expect(!model.isOn)
  }

  @Test func eachRefreshShowsWhatTheSystemReports() async {
    await model.refresh()
    service.state.withLock { $0.status = .on }
    await model.refresh()
    #expect(model.isOn)
    service.state.withLock { $0.status = .needsApproval }
    await model.refresh()
    #expect(model.isOn && model.needsApproval)
    service.state.withLock { $0.status = .off }
    await model.refresh()
    #expect(!model.isOn && !model.needsApproval)
  }

  @Test func aNeededApprovalIsNoFailureAndOffersTheSettings() async {
    service.state.withLock {
      $0.afterRegister = .needsApproval
      $0.error = SampleError("Operation not permitted")
    }
    await model.turn(on: true)
    #expect(model.needsApproval)
    #expect(model.error == nil)
    model.openSettings()
    #expect(service.calls.last == .openSettings)
  }

  @Test func aFailureShowsItsErrorAndTheRealState() async {
    service.state.withLock { $0.error = SampleError("invalid signature") }
    await model.turn(on: true)
    #expect(!model.isOn)
    #expect(model.error?.technical == "invalid signature")
    service.state.withLock { $0.error = nil }
    await model.turn(on: true)
    #expect(model.isOn)
    #expect(model.error == nil)
  }

  @Test func aDebugBuildNeverAsksTheSystem() async {
    let model = LoginItemModel(service: service, isAvailable: false)
    await model.refresh()
    await model.turn(on: true)
    #expect(!model.isAvailable && !model.isOn)
    #expect(service.calls.isEmpty)
    #expect(!BuildMode(isDebug: true, isInSandbox: true).canStartAtLogin)
    #expect(BuildMode(isDebug: false, isInSandbox: false).canStartAtLogin)
  }
}
