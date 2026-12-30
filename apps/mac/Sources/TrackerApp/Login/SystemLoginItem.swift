import ServiceManagement

public struct SystemLoginItem: LoginItemService {
  public init() {}

  public func status() -> LoginItemStatus {
    switch SMAppService.mainApp.status {
    case .enabled: .on
    case .requiresApproval: .needsApproval
    case .notRegistered, .notFound: .off
    @unknown default: .off
    }
  }

  public func register() throws { try SMAppService.mainApp.register() }
  public func unregister() throws { try SMAppService.mainApp.unregister() }
  public func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}
