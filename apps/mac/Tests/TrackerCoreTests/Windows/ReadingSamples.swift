import TrackerCore

func sampleReading(
  app: String? = "com.example.editor", appName: String? = "Editor", webAddressApps: [String] = ["com.example.browser"],
  declaresWebAddresses: Bool = false, manifestParent: String? = nil, startAddress: String? = nil,
  title: String? = nil, document: String? = nil, documentKind: DocumentKind? = nil, tab: TabAnswer? = nil
) -> WindowReading {
  WindowReading(
    app: app, appName: appName, webAddressApps: webAddressApps, declaresWebAddresses: declaresWebAddresses,
    manifestParent: manifestParent, startAddress: startAddress, title: title, document: document,
    documentKind: documentKind, tab: tab)
}

func sampleSettings(apps: [String] = [], sites: [String] = []) -> CaptureSettings {
  CaptureSettings(windows: true, chromeTabs: true, excludedApps: apps, excludedSites: sites)
}

func shownApp(_ app: String, name: String? = nil) -> WindowFront {
  .shown(
    ShownWindow(
      app: app, appName: name, title: nil, document: nil, documentKind: nil, address: nil, webApp: nil))
}
