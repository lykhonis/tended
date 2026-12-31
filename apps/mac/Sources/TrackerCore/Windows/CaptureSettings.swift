public struct CaptureSettings: Sendable, Equatable, Codable {
  public let windows: Bool
  public let chromeTabs: Bool
  public let excludedApps: [String]
  public let excludedSites: [String]

  public init(windows: Bool, chromeTabs: Bool, excludedApps: [String], excludedSites: [String]) {
    self.windows = windows
    self.chromeTabs = chromeTabs
    self.excludedApps = excludedApps
    self.excludedSites = excludedSites
  }

  public static let defaults = CaptureSettings(windows: false, chromeTabs: false, excludedApps: [], excludedSites: [])

  public func replacing(
    windows: Bool? = nil, chromeTabs: Bool? = nil, excludedApps: [String]? = nil, excludedSites: [String]? = nil
  ) -> CaptureSettings {
    CaptureSettings(
      windows: windows ?? self.windows, chromeTabs: chromeTabs ?? self.chromeTabs,
      excludedApps: excludedApps ?? self.excludedApps, excludedSites: excludedSites ?? self.excludedSites)
  }

  public func excludes(app: String) -> Bool {
    excludedApps.contains { AppIdentifier.isSameOrBelow(app, $0) }
  }

  public func excludes(host: String) -> Bool {
    let candidate = WebAddress.comparableHost(host)
    guard !candidate.isEmpty else { return false }
    return excludedSites.contains { entry in
      let site = WebAddress.comparableHost(entry)
      return WebAddress.isSameOrBelow(host: candidate, site: site)
    }
  }

  public func excluding(app: String) -> CaptureSettings {
    excludes(app: app) ? self : replacing(excludedApps: excludedApps + [app])
  }

  public func excluding(site: String) -> CaptureSettings {
    let host = WebAddress.comparableHost(site)
    guard !host.isEmpty else { return self }
    let present = excludedSites.contains { WebAddress.comparableHost($0) == host }
    return present ? self : replacing(excludedSites: excludedSites + [host])
  }
}
