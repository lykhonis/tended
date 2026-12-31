import Foundation
import Testing
import TrackerCore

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
