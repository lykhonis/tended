import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct CaptureWideningsTests {
  private static let excluding = CaptureSettings(
    windows: true, chromeTabs: false, excludedApps: [], excludedSites: ["bank.example"])
  private static let recordingAll = excluding.replacing(excludedSites: [])
  private static let bankGoes = ConfigChange(
    path: "/capture/excludedSites/bank.example", before: "bank.example", after: nil)
  private static let windowsGoOn = ConfigChange(path: "/capture/windows", before: "false", after: "true")

  private func version(
    _ number: Int, _ capture: CaptureSettings, _ origin: ConfigOrigin = .file, rate: Int = 100, undone: Bool = false
  ) -> ConfigVersion {
    ConfigVersion(
      version: number,
      document: document([client("client-a", terms(amount(Decimal(rate))))]).replacing(capture: capture),
      origin: origin, acceptedAt: Int64(number) * 1_000, appliesFrom: "2026-01-01", undone: undone)
  }

  private func widenings(_ versions: ConfigVersion..., above reviewed: Int = 0) -> [CaptureWidening] {
    ConfigHistory(versions: versions).captureWidenings(above: reviewed)
  }

  private func widening(_ version: Int, _ change: ConfigChange) -> CaptureWidening? {
    CaptureWidening(version: version, acceptedAt: Int64(version) * 1_000, change: change)
  }

  @Test func aLaterChangeOfSomethingElseLeavesItListedUntilItIsReviewed() {
    let history = ConfigHistory(versions: [
      version(4, Self.excluding, .app), version(5, Self.recordingAll), version(6, Self.recordingAll, rate: 110),
    ])
    #expect(history.captureWidenings(above: 0) == [widening(5, Self.bankGoes)])
    #expect(history.captureWidenings(above: 4) == [widening(5, Self.bankGoes)])
    #expect(history.captureWidenings(above: 5).isEmpty)
  }

  @Test(arguments: [
    ConfigChange(path: "/capture/windows", before: "true", after: "false"),
    ConfigChange(path: "/capture/excludedSites/bank.example", before: nil, after: "bank.example"),
    ConfigChange(path: "/capture/other", before: "a", after: nil),
    ConfigChange(path: "/clients/client-a/rate", before: "100", after: nil),
  ])
  func aChangeWithoutAKindIsNoWidening(change: ConfigChange) {
    #expect(change.captureWidening == nil && !change.widensCapture)
    #expect(CaptureWidening(version: 1, acceptedAt: 0, change: change) == nil)
  }

  @Test func aVersionMadeInTheAppIsNotListed() {
    #expect(widenings(version(1, Self.excluding, .app), version(2, Self.recordingAll, .app)).isEmpty)
  }

  @Test func anUndoneVersionIsNotListed() {
    #expect(widenings(version(1, Self.excluding, .app), version(2, Self.recordingAll, undone: true)).isEmpty)
  }

  @Test func aVersionAboveAnUndoneOneIsComparedWithTheLastThatCounts() {
    let first = version(1, Self.excluding, .app)
    #expect(
      widenings(first, version(2, Self.recordingAll, undone: true), version(3, Self.recordingAll, rate: 110))
        == [widening(3, Self.bankGoes)])
    #expect(
      widenings(first, version(2, .defaults, undone: true), version(3, Self.excluding, rate: 110)).isEmpty)
  }

  @Test func theFirstVersionIsComparedWithTheEmptyConfiguration() {
    #expect(widenings(version(1, Self.excluding)) == [widening(1, Self.windowsGoOn)])
    #expect(widenings(version(1, Self.excluding.replacing(windows: false))).isEmpty)
  }

  @Test func aVersionWithEveryEarlierOneUndoneIsComparedWithTheEmptyConfiguration() {
    #expect(
      widenings(version(1, Self.excluding, .app, undone: true), version(2, Self.recordingAll))
        == [widening(2, Self.windowsGoOn)])
    #expect(
      widenings(
        version(1, Self.excluding, .app, undone: true), version(2, Self.excluding, undone: true),
        version(3, Self.recordingAll)) == [widening(3, Self.windowsGoOn)])
  }

  @Test func anExclusionThatWasPutBackIsStillListed() {
    #expect(
      widenings(version(1, Self.excluding, .app), version(2, Self.recordingAll), version(3, Self.excluding))
        == [widening(2, Self.bankGoes)])
  }

  @Test func theOldestComesFirst() {
    #expect(
      widenings(version(3, Self.recordingAll), version(1, Self.excluding), version(2, Self.excluding, rate: 110))
        == [widening(1, Self.windowsGoOn), widening(3, Self.bankGoes)])
  }

  private func expected(_ versions: [ConfigVersion], above reviewed: Int) -> [CaptureWidening] {
    var before = CaptureSettings.defaults
    var found: [CaptureWidening] = []
    for version in versions where !version.undone {
      let after = version.document.capture
      defer { before = after }
      guard version.origin == .file, version.version > reviewed else { continue }
      var changes: [ConfigChange] = []
      if after.windows, !before.windows { changes.append(Self.windowsGoOn) }
      if after.chromeTabs, !before.chromeTabs {
        changes.append(ConfigChange(path: "/capture/chromeTabs", before: "false", after: "true"))
      }
      for app in before.excludedApps where !after.excludedApps.contains(app) {
        changes.append(ConfigChange(path: "/capture/excludedApps/\(app)", before: app, after: nil))
      }
      for site in before.excludedSites where !after.excludedSites.contains(site) {
        changes.append(ConfigChange(path: "/capture/excludedSites/\(site)", before: site, after: nil))
      }
      found += changes.compactMap {
        CaptureWidening(version: version.version, acceptedAt: version.acceptedAt, change: $0)
      }
    }
    return found
  }

  @Test(arguments: 0..<500 as Range<UInt64>)
  func theListIsExactlyWhatTheVersionsFromTheFileWidened(seed: UInt64) {
    var random = RandomCapture(generator: SeededGenerator(seed: seed))
    let count = Int.random(in: 1...8, using: &random.generator)
    let isOnlyTheLastLeft = random.chance(25)
    let versions = (1...count).map { number in
      version(
        number, random.capture(), random.chance(60) ? .file : .app, rate: number,
        undone: isOnlyTheLastLeft ? number < count : random.chance(30))
    }
    let reviewed = Int.random(in: 0...count, using: &random.generator)
    #expect(
      ConfigHistory(versions: versions).captureWidenings(above: reviewed) == expected(versions, above: reviewed))
  }

  private func excluding(_ entries: [String], _ list: ExclusionList) -> CaptureSettings {
    switch list {
    case .apps: .defaults.replacing(windows: true, excludedApps: entries)
    case .sites: .defaults.replacing(windows: true, excludedSites: entries)
    }
  }

  private func removal(_ version: Int, of entry: String, _ list: ExclusionList) -> CaptureWidening? {
    widening(version, ConfigChange(path: "/capture/\(list.key)/\(entry)", before: entry, after: nil))
  }

  @Test(arguments: [
    Removal("one below beside its cover", .sites, ["mail.bank.example", "bank.example"], ["bank.example"], []),
    Removal("one replaced by its cover", .sites, ["mail.bank.example"], ["bank.example"], []),
    Removal("one in another letter case", .sites, ["Bank.example"], ["bank.example"], []),
    Removal("a cover replaced by one below", .sites, ["bank.example"], ["mail.bank.example"], ["bank.example"]),
    Removal(
      "both at once", .sites, ["mail.bank.example", "bank.example"], [], ["mail.bank.example", "bank.example"]),
    Removal(
      "one beside an unrelated one", .sites, ["bank.example", "shop.example"], ["shop.example"], ["bank.example"]),
    Removal(
      "one beside another that only ends like it", .sites, ["bank.example", "mybank.example"], ["mybank.example"],
      ["bank.example"]),
    Removal(
      "one below beside its cover", .apps, ["com.example.app.helper", "com.example.app"], ["com.example.app"], []),
    Removal("one replaced by its cover", .apps, ["com.example.app.helper"], ["com.example.app"], []),
    Removal("one in another letter case", .apps, ["com.Example.App"], ["com.example.app"], []),
    Removal(
      "a cover replaced by one below", .apps, ["com.example.app"], ["com.example.app.helper"], ["com.example.app"]),
    Removal(
      "both at once", .apps, ["com.example.app.helper", "com.example.app"], [],
      ["com.example.app.helper", "com.example.app"]),
    Removal(
      "one beside an unrelated one", .apps, ["com.example.app", "com.example.chat"], ["com.example.chat"],
      ["com.example.app"]),
  ])
  func aRemovedEntryIsListedOnlyWhenNothingElseExcludesIt(_ removal: Removal) {
    let found = widenings(
      version(1, excluding(removal.before, removal.list), .app), version(2, excluding(removal.after, removal.list)))
    #expect(found == removal.listed.map { self.removal(2, of: $0, removal.list) })
  }

  @Test func aCoverThatGoesInALaterVersionIsListedThen() {
    let both = version(4, excluding(["mail.bank.example", "bank.example"], .sites), .app)
    let coverOnly = version(5, excluding(["bank.example"], .sites))
    let none = excluding([], .sites)
    #expect(widenings(both, coverOnly).isEmpty)
    for reviewed in [0, 5] {
      #expect(
        widenings(both, coverOnly, version(6, none), above: reviewed) == [removal(6, of: "bank.example", .sites)])
    }
    #expect(widenings(both, coverOnly, version(6, none, .app)).isEmpty)
    #expect(widenings(both, coverOnly, version(6, none, undone: true)).isEmpty)
  }

  private static let appPool = [
    "com.example", "com.example.app", "com.Example.App", "com.example.app.helper", "COM.example.app.helper.one",
    "com.example.apple", "com.example.chat",
  ]
  private static let hostPool = [
    "example", "bank.example", "Bank.Example", "mail.bank.example", "a.MAIL.bank.example", "mybank.example",
    "shop.example",
  ]

  private func isSameOrBelow(host: String, _ entry: String) -> Bool {
    let (host, entry) = (host.lowercased(), entry.lowercased())
    return host == entry || host.hasSuffix(".\(entry)")
  }

  private func isSameOrBelow(app: String, _ entry: String) -> Bool {
    let (app, entry) = (app.lowercased(), entry.lowercased())
    return app == entry || app.hasPrefix("\(entry).")
  }

  @Test(arguments: 0..<2000 as Range<UInt64>)
  func whatIsNoLongerExcludedIsListedAndNothingElse(seed: UInt64) {
    var random = RandomCapture(generator: SeededGenerator(seed: seed))
    func capture() -> CaptureSettings {
      CaptureSettings(
        windows: random.chance(50), chromeTabs: random.chance(50),
        excludedApps: Self.appPool.filter { _ in random.chance(30) }.shuffled(using: &random.generator),
        excludedSites: Self.hostPool.filter { _ in random.chance(30) }.shuffled(using: &random.generator))
    }
    let (before, after) = (capture(), capture())
    let kinds = widenings(version(1, before, .app), version(2, after)).map(\.kind)
    let apps = kinds.compactMap { if case .app(let bundleID) = $0 { bundleID } else { nil } }
    let sites = kinds.compactMap { if case .site(let host) = $0 { host } else { nil } }
    for app in Self.appPool where before.excludes(app: app) && !after.excludes(app: app) {
      #expect(apps.contains { isSameOrBelow(app: app, $0) }, "\(app)")
    }
    for host in Self.hostPool where before.excludes(host: host) && !after.excludes(host: host) {
      #expect(sites.contains { isSameOrBelow(host: host, $0) }, "\(host)")
    }
    #expect(!apps.contains { after.excludes(app: $0) } && !sites.contains { after.excludes(host: $0) })
    #expect(kinds.contains(.source(.windows)) == (after.windows && !before.windows))
    #expect(kinds.contains(.source(.chromeTabs)) == (after.chromeTabs && !before.chromeTabs))
  }
}

enum ExclusionList: Sendable {
  case apps, sites

  var key: String {
    switch self {
    case .apps: "excludedApps"
    case .sites: "excludedSites"
    }
  }
}

struct Removal: Sendable, CustomTestStringConvertible {
  let testDescription: String
  let list: ExclusionList
  let before: [String]
  let after: [String]
  let listed: [String]

  init(_ name: String, _ list: ExclusionList, _ before: [String], _ after: [String], _ listed: [String]) {
    testDescription = "\(list): \(name)"
    self.list = list
    self.before = before
    self.after = after
    self.listed = listed
  }
}
