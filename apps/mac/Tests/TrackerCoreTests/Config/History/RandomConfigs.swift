import Foundation
import TrackerCore

/// Makes valid documents and histories from a seeded generator.
struct RandomConfigs<Generator: RandomNumberGenerator> {
  var generator: Generator

  private static var clientIDs: [String] { ["client-a", "client-b", "client-c"] }
  private static var projectIDs: [String] { ["website", "app"] }
  private static var paths: [String] {
    ["/work", "/work/a", "/work/a/site", "/work/a/site/docs", "/work/ab", "/work/b", "/play", "/play/ü \"x\" ~"]
  }
  private static var names: [String] { ["no", "1e3", "Ünï \u{1F600}", "a \"quoted\" \\ name", "tab\\t", "日本"] }

  static func day(_ number: Int) -> LocalDay {
    "2026-01-" + (number < 10 ? "0" : "") + String(number)
  }

  mutating func chance(_ percent: Int) -> Bool {
    Int.random(in: 0..<100, using: &generator) < percent
  }

  mutating func perHour() -> Decimal {
    let decimals = Int.random(in: 0...4, using: &generator)
    let digits = Int64.random(in: 0...(chance(10) ? Int64.max : 9_999_999), using: &generator)
    return Decimal(sign: .plus, exponent: -decimals, significand: Decimal(digits))
  }

  mutating func price() -> (rate: Rate?, agentRate: Rate?) {
    guard chance(80) else { return (nil, nil) }
    let currency = chance(50) ? "EUR" : "USD"
    return (amount(perHour(), currency), chance(50) ? amount(perHour(), currency) : nil)
  }

  mutating func roundingMode() -> RoundingMode {
    [.up, .nearest, .none].randomElement(using: &generator) ?? .up
  }

  mutating func integer(_ range: ClosedRange<Int>) -> Int {
    Int.random(in: range, using: &generator)
  }

  mutating func terms() -> BillingTerms {
    let price = price()
    return BillingTerms(
      rate: price.rate, agentBilled: chance(50), agentRate: price.agentRate,
      agentGrouping: chance(50) ? .separate : .merged, attendedWaitBilled: chance(50),
      attendedWaitLimitSeconds: chance(50) ? integer(0...7200) : nil,
      roundingStepMinutes: chance(50) ? integer(1...60) : nil, roundingMode: chance(50) ? roundingMode() : nil)
  }

  mutating func settings() -> GlobalSettings {
    GlobalSettings(
      idleAfterSeconds: integer(120...3600), attendedWaitLimitSeconds: integer(0...7200),
      readingSecondsPer1000Tokens: integer(0...3600), readingLimitSeconds: integer(0...3600),
      agentRunLimitSeconds: integer(60...86400), roundingStepMinutes: integer(1...60), roundingMode: roundingMode())
  }

  private mutating func capture() -> CaptureSettings {
    var random = RandomCapture(generator: generator)
    defer { generator = random.generator }
    return random.capture()
  }

  mutating func document() -> ConfigDocument {
    var sites = RandomCapture<Generator>.sites.shuffled(using: &generator)
    var apps = RandomCapture<Generator>.apps.shuffled(using: &generator)
    var free = Self.paths.shuffled(using: &generator)
    var clients: [ConfigClient] = []
    for id in Self.clientIDs where chance(70) {
      let projects = Self.projectIDs.filter { _ in chance(50) }
        .map { ConfigProject(id: $0, name: name($0), archived: chance(20)) }
      let folders = free.prefix(integer(0...2)).map { path in
        ConfigFolder(path: path, projectID: chance(50) ? projects.randomElement(using: &generator)?.id : nil)
      }
      free.removeFirst(folders.count)
      let ownSites = sites.prefix(integer(0...2)).map { site in
        ConfigSite(site: site, projectID: chance(50) ? projects.randomElement(using: &generator)?.id : nil)
      }
      sites.removeFirst(ownSites.count)
      let ownApps = apps.prefix(integer(0...1)).map { app in
        ConfigApp(bundleID: app, projectID: chance(50) ? projects.randomElement(using: &generator)?.id : nil)
      }
      apps.removeFirst(ownApps.count)
      clients.append(
        ConfigClient(
          id: id, name: name(id), archived: chance(20), terms: terms(), projects: projects, folders: folders,
          sites: ownSites, apps: ownApps))
    }
    let settings = settings()
    let ignored = Array(free.prefix(integer(0...2)))
    free.removeFirst(ignored.count)
    let shared = chance(50) ? free.prefix(integer(1...2)).map { ConfigSharedFolder(path: $0) } : []
    return ConfigDocument(
      settings: settings, clients: clients, ignoredFolders: ignored, sharedFolders: shared,
      ignoredSites: Array(sites.prefix(integer(0...2))), ignoredApps: Array(apps.prefix(integer(0...2))),
      capture: capture())
  }

  /// Versions of which each changes a few values of the one before, with start days in January and some undone.
  mutating func versions() -> [ConfigVersion] {
    var last = document()
    return (1...integer(1...8)).map { number in
      last = changed(last)
      return ConfigVersion(
        version: number, document: last, origin: .file, acceptedAt: Int64(number),
        appliesFrom: Self.day(integer(1...20)), undone: chance(25))
    }
  }

  private mutating func name(_ id: String) -> String {
    (Self.names.randomElement(using: &generator) ?? "") + " " + id
  }

  private mutating func changed(_ document: ConfigDocument) -> ConfigDocument {
    if chance(20) { return self.document() }
    let clients = document.clients.map { client in
      ConfigClient(
        id: client.id, name: client.name, archived: client.archived, terms: changed(client.terms),
        projects: client.projects, folders: client.folders, sites: client.sites, apps: client.apps)
    }
    return ConfigDocument(
      settings: chance(30) ? settings() : document.settings, clients: clients, ignoredFolders: document.ignoredFolders,
      sharedFolders: document.sharedFolders, ignoredSites: document.ignoredSites, ignoredApps: document.ignoredApps,
      capture: chance(20) ? capture() : document.capture)
  }

  private mutating func changed(_ terms: BillingTerms) -> BillingTerms {
    var price = (rate: terms.rate, agentRate: terms.agentRate)
    if chance(20) {
      price = self.price()
    } else if let rate = price.rate, chance(40) {
      price.agentRate = amount(perHour(), rate.currency)
    } else if let rate = price.rate, chance(30) {
      price.rate = amount(perHour(), rate.currency)
    }
    return BillingTerms(
      rate: price.rate, agentBilled: chance(20) ? !terms.agentBilled : terms.agentBilled, agentRate: price.agentRate,
      agentGrouping: terms.agentGrouping, attendedWaitBilled: terms.attendedWaitBilled,
      attendedWaitLimitSeconds: terms.attendedWaitLimitSeconds, roundingStepMinutes: terms.roundingStepMinutes,
      roundingMode: terms.roundingMode)
  }
}
