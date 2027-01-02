import Foundation
import Testing
import TrackerTestSupport

@testable import TrackerCore

@Suite struct CaptureSettingsTests {
  private let full = CaptureSettings(
    windows: true, chromeTabs: true, excludedApps: ["com.example.chat"], excludedSites: ["bank.example"])

  private let changes: [String: (CaptureSettings) -> CaptureSettings] = [
    "windows": { $0.replacing(windows: false) },
    "chromeTabs": { $0.replacing(chromeTabs: false) },
    "excludedApps": { $0.replacing(excludedApps: []) },
    "excludedSites": { $0.replacing(excludedSites: []) },
  ]

  @Test func defaultsHaveBothSwitchesOffAndNothingExcluded() {
    #expect(
      CaptureSettings.defaults
        == CaptureSettings(windows: false, chromeTabs: false, excludedApps: [], excludedSites: []))
  }

  @Test func replacingNothingKeepsEveryValue() {
    #expect(full.replacing() == full)
  }

  @Test func aNamedValueIsTheValueGiven() {
    #expect(!full.replacing(windows: false).windows)
    #expect(!full.replacing(chromeTabs: false).chromeTabs)
    #expect(full.replacing(excludedApps: ["com.example.other"]).excludedApps == ["com.example.other"])
    #expect(full.replacing(excludedSites: ["other.example"]).excludedSites == ["other.example"])
  }

  @Test func aRowChangesOnlyItsValue() {
    for (label, change) in changes {
      #expect(
        changedLabels(from: full, to: change(full)) == [label],
        "replacing for \(label) must change that value and no other of CaptureSettings")
    }
  }

  @Test func everyStoredValueHasARow() {
    let labels = Set(stored(full).keys)
    for label in labels {
      #expect(changes[label] != nil, "CaptureSettings.\(label) has no row: add it to replacing and to the table")
    }
    for label in changes.keys {
      #expect(labels.contains(label), "The table names \(label), which CaptureSettings does not store")
    }
  }

  @Test func noStoredValueIsOptional() {
    for child in Mirror(reflecting: full).children {
      #expect(Mirror(reflecting: child.value).displayStyle != .optional, "\(child.label ?? "") is optional")
    }
  }

  @Test func aHostExcludesItselfAndTheHostsBelowIt() {
    let settings = CaptureSettings.defaults.replacing(excludedSites: ["bank.example"])
    #expect(settings.excludes(host: "bank.example"))
    #expect(settings.excludes(host: "www.bank.example"))
    #expect(settings.excludes(host: "a.b.bank.example"))
    #expect(settings.excludes(host: "BANK.example"))
    #expect(settings.excludes(host: "bank.example."))
  }

  @Test func aHostThatOnlyEndsInTheSameLettersIsNotExcluded() {
    let settings = CaptureSettings.defaults.replacing(excludedSites: ["bank.example"])
    #expect(!settings.excludes(host: "mybank.example"))
    #expect(!settings.excludes(host: "bank.example.org"))
    #expect(!settings.excludes(host: "example"))
    #expect(!settings.excludes(host: ""))
  }

  @Test func anExcludedSiteInUnicodeExcludesItsAsciiForm() {
    let settings = CaptureSettings.defaults.replacing(excludedSites: ["b\u{FC}cher.example"])
    #expect(settings.excludes(host: "xn--bcher-kva.example"))
    #expect(settings.excludes(host: "www.xn--bcher-kva.example"))
  }

  @Test func anAppIsComparedWithoutRegardToCase() {
    let settings = CaptureSettings.defaults.replacing(excludedApps: ["com.Example.Chat"])
    #expect(settings.excludes(app: "COM.example.chat"))
    #expect(!settings.excludes(app: "com.example.other"))
  }

  @Test func anAppBelowAnExcludedOneIsExcludedAndOneThatOnlyBeginsWithItIsNot() {
    let settings = CaptureSettings.defaults.replacing(excludedApps: ["com.Example.Chat"])
    #expect(settings.excludes(app: "com.example.chat.helper"))
    #expect(settings.excludes(app: "COM.EXAMPLE.CHAT.a.b"))
    #expect(!settings.excludes(app: "com.example.chatty"))
    #expect(!settings.excludes(app: "com.example"))
  }

  @Test func aMarkBehindTheDotDoesNotHideAnAppBelowAnExcludedOne() {
    let settings = CaptureSettings.defaults.replacing(excludedApps: ["com.example.chat"])
    #expect(settings.excludes(app: "com.example.chat.\u{301}helper"))
    #expect(!settings.excludes(app: "com.example.chat\u{301}"))
  }

  @Test func aMarkBehindTheDotDoesNotHideAHostBelowAnExcludedOne() {
    let settings = CaptureSettings.defaults.replacing(excludedSites: ["bank.example"])
    #expect(!settings.excludes(host: "mybank.example"))
    #expect(settings.excludes(host: "www.bank.example"))
    #expect(!settings.excludes(host: "www.bank.example\u{301}"))
  }

  private func randomName(_ generator: inout SeededGenerator) -> String {
    let parts = [
      "bank", "Bank", "BANK", "mail", "example", "com", "app", "b\u{FC}cher", "bu\u{308}cher", "xn--bcher-kva",
      "\u{301}", "", " ", "a/b", "a:1", "\u{130}",
    ]
    let count = Int.random(in: 0...4, using: &generator)
    return (0..<count).map { _ in parts.randomElement(using: &generator) ?? "" }.joined(separator: ".")
  }

  private func isCoveredApp(_ app: String, by entry: String) -> Bool {
    let (app, entry) = (Array(app.lowercased().utf8), Array(entry.lowercased().utf8))
    return !entry.isEmpty && (app == entry || app.starts(with: entry + Array(".".utf8)))
  }

  private func isCoveredHost(_ host: String, by entry: String) -> Bool {
    let host = Array(WebAddress.comparableHost(host).utf8)
    let entry = Array(WebAddress.comparableHost(entry).utf8)
    return !entry.isEmpty && (host == entry || host.reversed().starts(with: (Array(".".utf8) + entry).reversed()))
  }

  @Test(arguments: 0..<3000 as Range<UInt64>)
  func anEntryCoversItselfAndWhatLiesBelowItAndNothingElse(seed: UInt64) {
    var generator = SeededGenerator(seed: seed)
    let entries = (0..<Int.random(in: 0...6, using: &generator)).map { _ in randomName(&generator) }
    let settings = CaptureSettings.defaults.replacing(excludedApps: entries, excludedSites: entries)
    for name in (0..<20).map({ _ in randomName(&generator) }) + entries + entries.map({ "mail.\($0)" }) {
      #expect(settings.excludes(app: name) == entries.contains { isCoveredApp(name, by: $0) }, "\(name) \(entries)")
      #expect(settings.excludes(host: name) == entries.contains { isCoveredHost(name, by: $0) }, "\(name) \(entries)")
    }
  }

  @Test func excludingAnAppTwiceIsTheSameAsOnce() {
    let once = CaptureSettings.defaults.excluding(app: "com.example.chat")
    #expect(once.excludedApps == ["com.example.chat"])
    #expect(once.excluding(app: "com.example.chat") == once)
    #expect(once.excluding(app: "COM.EXAMPLE.CHAT") == once)
    #expect(once.excludes(app: "com.example.chat"))
  }

  @Test func excludingASiteTwiceIsTheSameAsOnce() {
    let once = CaptureSettings.defaults.excluding(site: "bank.example")
    #expect(once.excludedSites == ["bank.example"])
    #expect(once.excluding(site: "bank.example") == once)
    #expect(once.excluding(site: "Bank.Example") == once)
    #expect(once.excludes(host: "www.bank.example"))
  }

  @Test func excludingKeepsTheOtherValues() {
    let result = full.excluding(app: "com.example.mail").excluding(site: "other.example")
    #expect(result.windows && result.chromeTabs)
    #expect(result.excludedApps == ["com.example.chat", "com.example.mail"])
    #expect(result.excludedSites == ["bank.example", "other.example"])
  }

  @Test func settingsEncodeAndDecodeToThemselves() throws {
    let data = try JSONEncoder().encode(full)
    #expect(try JSONDecoder().decode(CaptureSettings.self, from: data) == full)
  }

  private func stored(_ value: Any) -> [String: String] {
    Dictionary(
      uniqueKeysWithValues: Mirror(reflecting: value).children.compactMap { child in
        child.label.map { ($0, String(describing: child.value)) }
      })
  }

  private func changedLabels(from before: Any, to after: Any) -> Set<String> {
    let old = stored(before)
    let new = stored(after)
    return Set(old.keys.filter { old[$0] != new[$0] })
  }
}
