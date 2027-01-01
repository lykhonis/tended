import TrackerCollect

enum ChromeCommand: Sendable, Equatable {
  enum Mode: String {
    case normal, incognito
  }

  case makeWindow(Mode)
  case makeTab(window: String, address: String)
  case load(String, tab: String, window: String)
  case show(tab: String, window: String)
  case closeWindow(String)

  var event: ChromeEvent {
    switch self {
    case .makeWindow(let mode): .makeWindow(mode: mode.rawValue)
    case .makeTab(let window, let address): .makeTab(window: window, address: address)
    case .load(let address, let tab, let window): .set(.address, of: .tab(id: tab, window: window), to: .text(address))
    case .show(let tab, let window):
      .set(.activeTab, of: .window(id: window), to: .object(.tab(id: tab, window: window)))
    case .closeWindow(let window): .close(.window(id: window))
    }
  }
}
