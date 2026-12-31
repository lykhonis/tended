public enum AppKind: Sendable, Equatable {
  case browser
  case webApp(parent: String)
  case other
}

public enum WindowPrivacy {
  public static let noBrowsers: Set<String> = ["com.googlecode.iterm2"]
  public static let alwaysExcluded: Set<String> = ["com.apple.Passwords", "com.apple.keychainaccess"]

  private static let passwordApps = CaptureSettings(
    windows: false, chromeTabs: false, excludedApps: Array(alwaysExcluded), excludedSites: [])

  public static let titleLimit = 300
  public static let pathLimit = 1024
  public static let documentLimit = 1024
  public static let identifierLimit = 255

  public static func kind(of reading: WindowReading) -> AppKind {
    guard let app = reading.app?.lowercased() else { return .other }
    if isNoBrowser(app) { return .other }
    if let parent = reading.manifestParent { return .webApp(parent: parent) }
    let listed = reading.webAddressApps.filter { !isNoBrowser($0.lowercased()) }
    if reading.declaresWebAddresses || listed.contains(where: { $0.lowercased() == app }) { return .browser }
    let parents = listed.filter { AppIdentifier.isBelow(app, $0) }
    if let parent = parents.max(by: { $0.count < $1.count }) { return .webApp(parent: parent) }
    return listed.isEmpty ? .browser : .other
  }

  public static func filter(_ reading: WindowReading, settings: CaptureSettings) -> WindowFront {
    guard let app = reading.app else { return .none }
    guard !app.isEmpty, app.count <= identifierLimit else { return .withheld }
    let kind = kind(of: reading)
    if isExcluded(app, settings) { return .withheld }
    if let parent = reading.manifestParent, isExcluded(parent, settings) { return .withheld }
    if case .webApp(let parent) = kind, isExcluded(parent, settings) { return .withheld }
    if case .privateWindow = reading.tab { return .withheld }
    if case .tab(let address, _) = reading.tab, let host = WebAddress.stored(from: address)?.host,
      settings.excludes(host: host)
    {
      return .withheld
    }
    let name = displayName(of: reading, kind: kind)
    if case .webApp(let parent) = kind {
      guard let origin = webAppOrigin(parent: parent, startAddress: reading.startAddress, settings: settings) else {
        return .withheld
      }
      return .shown(
        ShownWindow(
          app: app, appName: name, title: nil, document: nil, documentKind: nil, address: nil, webApp: origin))
    }
    if let address = tabAddress(reading.tab) {
      return .shown(
        ShownWindow(
          app: app, appName: name, title: tabTitle(reading.tab), document: nil, documentKind: nil,
          address: address, webApp: nil))
    }
    if kind == .browser || reading.tab != nil { return shownApp(app, name) }
    let document = reading.document.flatMap { isStorablePath($0) ? $0 : nil }
    return .shown(
      ShownWindow(
        app: app, appName: name, title: cut(reading.title, to: titleLimit), document: document,
        documentKind: document == nil ? nil : reading.documentKind, address: nil, webApp: nil))
  }

  private static func shownApp(_ app: String, _ name: String?) -> WindowFront {
    .shown(
      ShownWindow(app: app, appName: name, title: nil, document: nil, documentKind: nil, address: nil, webApp: nil))
  }

  private static func isNoBrowser(_ loweredApp: String) -> Bool {
    noBrowsers.contains { $0.lowercased() == loweredApp }
  }

  private static func isExcluded(_ app: String, _ settings: CaptureSettings) -> Bool {
    passwordApps.excludes(app: app) || settings.excludes(app: app)
  }

  private static func displayName(of reading: WindowReading, kind: AppKind) -> String? {
    guard let name = reading.appName, !name.isEmpty, name.count <= identifierLimit else { return nil }
    if kind == .browser && !isKnownBrowser(reading) { return nil }
    return name
  }

  private static func isKnownBrowser(_ reading: WindowReading) -> Bool {
    guard let app = reading.app?.lowercased() else { return false }
    return reading.declaresWebAddresses || reading.webAddressApps.contains { $0.lowercased() == app }
  }

  private static func webAppOrigin(parent: String, startAddress: String?, settings: CaptureSettings) -> WebAppOrigin? {
    guard !parent.isEmpty, parent.count <= identifierLimit, let startAddress,
      let host = WebAddress.stored(from: startAddress)?.host, !settings.excludes(host: host)
    else { return nil }
    return WebAppOrigin(parent: parent, host: host)
  }

  private static func tabAddress(_ tab: TabAnswer?) -> WebAddress? {
    guard case .tab(let text, _) = tab, let address = WebAddress.stored(from: text) else { return nil }
    return WebAddress(
      scheme: address.scheme, host: address.host, port: address.port,
      path: address.path.map { String($0.prefix(pathLimit)) })
  }

  private static func tabTitle(_ tab: TabAnswer?) -> String? {
    guard case .tab(let text, let title?) = tab, let address = WebAddress.stored(from: text),
      address.host != nil
    else { return nil }
    if TitleComparison.holds(title, of: text) { return nil }
    return cut(title, to: titleLimit)
  }

  private static func isStorablePath(_ path: String) -> Bool {
    path.hasPrefix("/") && path.count <= documentLimit
  }

  private static func cut(_ text: String?, to limit: Int) -> String? {
    guard let text, !text.isEmpty else { return nil }
    return String(text.prefix(limit))
  }
}
