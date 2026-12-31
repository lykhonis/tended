import TrackerCore

public struct TakenReading: Sendable, Equatable {
  public let reading: WindowReading
  public let failure: WindowReadFailure?

  public init(reading: WindowReading, failure: WindowReadFailure?) {
    self.reading = reading
    self.failure = failure
  }
}

public struct WindowReader: Sendable {
  private let system: any WindowSystem
  private let tabs: [any TabReading]
  private var seenApps: Set<String?> = []
  private var webAddressApps: [String] = []

  public init(system: any WindowSystem, tabs: [any TabReading]) {
    self.system = system
    self.tabs = tabs
  }

  public mutating func reading(of app: FrontApp, settings: CaptureSettings) async -> TakenReading {
    let known = reading(of: app)
    if WindowPrivacy.filter(known, settings: settings) == .withheld {
      return TakenReading(reading: known, failure: nil)
    }
    if seenApps.insert(app.bundleID).inserted || webAddressApps.isEmpty { webAddressApps = system.webAddressApps() }
    if let reader = tabs.first(where: { $0.browser.lowercased() == app.bundleID?.lowercased() }) {
      let readsTabs = settings.windows && settings.chromeTabs
      let tab = readsTabs ? await reader.activeTab(processID: app.processID) : nil
      return TakenReading(reading: reading(of: app, tab: tab), failure: nil)
    }
    let withoutWindow = reading(of: app)
    guard app.bundleID != nil, WindowPrivacy.kind(of: withoutWindow) == .other else {
      return TakenReading(reading: withoutWindow, failure: nil)
    }
    do {
      return TakenReading(reading: reading(of: app, window: try system.window(of: app)), failure: nil)
    } catch {
      return TakenReading(reading: withoutWindow, failure: error)
    }
  }

  private func reading(of app: FrontApp, window: WindowFacts? = nil, tab: TabAnswer? = nil) -> WindowReading {
    WindowReading(
      app: app.bundleID, appName: app.name, webAddressApps: webAddressApps,
      declaresWebAddresses: app.declaresWebAddresses, manifestParent: app.manifestParent,
      startAddress: app.startAddress, title: window?.title, document: window?.document,
      documentKind: window?.documentKind, tab: tab)
  }
}
