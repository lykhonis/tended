struct WindowRuleHistory: Sendable {
  private struct Match: Equatable, Sendable {
    let rule: WindowRule
    let target: Target
  }

  private struct SiteKey: Hashable, Sendable {
    let host: [UInt8]
    let port: Int?
    let path: [[UInt8]]?

    init?(_ site: SitePattern) {
      guard let host = WebAddress.hostAndThoseAbove(site.host).first else { return nil }
      self.host = host
      port = site.port
      path = site.path.map { WindowRuleHistory.names(in: Array($0.utf8)) }
    }

    var specificity: [Int] { [host.count, port == nil ? 0 : 1, path?.count ?? 0] }
  }

  private struct Site: Sendable {
    let key: SiteKey
    let match: DatedValue<Match?>
  }

  private struct App: Sendable {
    let key: String
    let match: DatedValue<Match?>
  }

  private let sites: [Site]
  private let apps: [App]

  init(versions: [FromDay<ConfigDocument>]) {
    let siteMatches = versions.map { FromDay(startDay: $0.startDay, value: Self.siteMatches(of: $0.value)) }
    let appMatches = versions.map { FromDay(startDay: $0.startDay, value: Self.appMatches(of: $0.value)) }
    sites = Set(siteMatches.flatMap(\.value.keys)).map { key in
      Site(
        key: key,
        match: DatedValue(
          defaultValue: nil, versions: siteMatches.map { FromDay(startDay: $0.startDay, value: $0.value[key]) }))
    }
    .sorted { $1.key.specificity.lexicographicallyPrecedes($0.key.specificity) }
    apps = Set(appMatches.flatMap(\.value.keys)).sorted().map { key in
      App(
        key: key,
        match: DatedValue(
          defaultValue: nil, versions: appMatches.map { FromDay(startDay: $0.startDay, value: $0.value[key]) }))
    }
  }

  func decision(address: WebAddress, on day: LocalDay) -> WindowDecision? {
    guard let host = address.host else { return nil }
    let hosts = Set(WebAddress.hostAndThoseAbove(host))
    let path = address.path.map { Self.names(in: Array($0.utf8)) }
    return sites.lazy
      .filter { hosts.contains($0.key.host) && Self.matches($0.key, port: address.effectivePort, path: path) }
      .compactMap { $0.match.value(on: day) }
      .first
      .map { WindowDecision(target: $0.target, rule: $0.rule) }
  }

  func decision(app: String, on day: LocalDay) -> WindowDecision? {
    apps.first { $0.key == AppIdentifier.key(app) }?.match.value(on: day)
      .map { WindowDecision(target: $0.target, rule: $0.rule) }
  }

  private static func matches(_ key: SiteKey, port: Int?, path: [[UInt8]]?) -> Bool {
    if let rulePort = key.port, rulePort != port { return false }
    guard let rulePath = key.path else { return true }
    guard let path else { return false }
    return path.starts(with: rulePath)
  }

  private static func names(in path: [UInt8]) -> [[UInt8]] {
    path.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false).map(Array.init)
  }

  private static func siteMatches(of document: ConfigDocument) -> [SiteKey: Match] {
    var matches: [SiteKey: Match] = [:]
    for client in document.clients {
      for site in client.sites {
        guard let key = SiteKey(site.site) else { continue }
        matches[key] = Match(
          rule: .site(site.site), target: .client(clientID: client.id, projectID: site.projectID))
      }
    }
    for site in document.ignoredSites {
      guard let key = SiteKey(site) else { continue }
      matches[key] = Match(rule: .site(site), target: .ignored)
    }
    return matches
  }

  private static func appMatches(of document: ConfigDocument) -> [String: Match] {
    var matches: [String: Match] = [:]
    for client in document.clients {
      for app in client.apps {
        matches[AppIdentifier.key(app.bundleID)] = Match(
          rule: .app(bundleID: app.bundleID), target: .client(clientID: client.id, projectID: app.projectID))
      }
    }
    for app in document.ignoredApps {
      matches[AppIdentifier.key(app)] = Match(rule: .app(bundleID: app), target: .ignored)
    }
    return matches
  }
}
