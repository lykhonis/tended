@testable import TrackerApp

struct NoLoginItem: LoginItemService {
  func status() -> LoginItemStatus { .off }
  func register() throws {}
  func unregister() throws {}
  func openSettings() {}
}
