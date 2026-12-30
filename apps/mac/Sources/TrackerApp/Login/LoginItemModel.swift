import Observation

public enum LoginItemStatus: Sendable, Equatable {
  case off, on
  /// Turned on, but macOS waits for the owner to allow it.
  case needsApproval
}

/// The start of the app at login, as macOS manages it.
public protocol LoginItemService: Sendable {
  func status() -> LoginItemStatus
  func register() throws
  func unregister() throws
  func openSettings()
}

@MainActor @Observable
public final class LoginItemModel {
  /// Whether this build can start at login. When not, macOS is never asked.
  let isAvailable: Bool
  private(set) var isChanging = false
  private(set) var error: Explanation?
  private var status = LoginItemStatus.off
  private let service: any LoginItemService

  public init(service: any LoginItemService, isAvailable: Bool) {
    self.service = service
    self.isAvailable = isAvailable
  }

  var isOn: Bool { status != .off }
  var needsApproval: Bool { status == .needsApproval }

  /// The owner can also change it in System Settings.
  func refresh() async {
    guard isAvailable else { return }
    status = await Blocking.run { [service] in service.status() }
  }

  func turn(on: Bool) async {
    guard isAvailable, !isChanging else { return }
    isChanging = true
    defer { isChanging = false }
    error = nil
    do {
      try await Blocking.run { [service] in try on ? service.register() : service.unregister() }
      await refresh()
    } catch {
      await refresh()
      // macOS also reports a failure when it only waits for the approval.
      if !needsApproval { self.error = .of(error, otherwise: "The start at login could not be changed.") }
    }
  }

  func openSettings() { service.openSettings() }
}
