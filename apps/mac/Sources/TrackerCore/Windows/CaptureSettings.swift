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

  var appExclusions: Exclusions {
    Exclusions(entries: excludedApps, nameAndThoseAbove: AppIdentifier.keyAndThoseAbove)
  }

  var siteExclusions: Exclusions {
    Exclusions(entries: excludedSites, nameAndThoseAbove: Self.hostAndThoseAbove)
  }

  public func excludes(app: String) -> Bool { appExclusions.cover(app) }

  public func excludes(host: String) -> Bool { siteExclusions.cover(host) }

  private static func hostAndThoseAbove(_ host: String) -> [[UInt8]] {
    let host = Array(WebAddress.comparableHost(host).utf8)
    guard !host.isEmpty else { return [] }
    return [host] + host.indices.filter { host[$0] == UInt8(ascii: ".") }.map { Array(host[($0 + 1)...]) }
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

struct Exclusions {
  private let entries: Set<[UInt8]>
  private let nameAndThoseAbove: (String) -> [[UInt8]]

  init(entries: [String], nameAndThoseAbove: @escaping (String) -> [[UInt8]]) {
    self.entries = Set(entries.compactMap { nameAndThoseAbove($0).first })
    self.nameAndThoseAbove = nameAndThoseAbove
  }

  func cover(_ name: String) -> Bool { nameAndThoseAbove(name).contains(where: entries.contains) }
}
