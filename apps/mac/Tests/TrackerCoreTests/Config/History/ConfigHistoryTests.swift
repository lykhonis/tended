import Foundation
import Testing
import TrackerCore

@Suite struct ConfigHistoryTests {
  private func idle(_ seconds: Int) -> ConfigDocument {
    document(settings: GlobalSettings.defaults.with(idleAfterSeconds: seconds))
  }

  private func idle(_ history: ConfigHistory, on day: LocalDay) -> Int {
    history.settings.value(on: day).idleAfterSeconds
  }

  @Test func withoutAVersionTheDefaultsApply() {
    let history = ConfigHistory(versions: [])
    #expect(history.inForce == nil)
    #expect(history.current == Config.empty)
    #expect(history.settings.value(on: "2026-01-01") == .defaults)
    #expect(history.target(folder: "/work", on: "2026-01-01") == .unassigned)
  }

  @Test func aValueAppliesFromTheStartDayOfItsVersion() {
    let history = ConfigHistory(versions: [
      version(1, idle(240), from: "2026-01-05"), version(2, idle(300), from: "2026-01-10"),
    ])
    #expect(idle(history, on: "2026-01-04") == 180)
    #expect(idle(history, on: "2026-01-05") == 240)
    #expect(idle(history, on: "2026-01-09") == 240)
    #expect(idle(history, on: "2026-01-10") == 300)
    #expect(idle(history, on: "2027-01-01") == 300)
  }

  @Test func theHighestVersionThatHasStartedDecides() {
    let earlier = ConfigHistory(versions: [
      version(1, idle(240), from: "2026-01-10"), version(2, idle(300), from: "2026-01-05"),
    ])
    #expect(idle(earlier, on: "2026-01-04") == 180)
    #expect(idle(earlier, on: "2026-01-05") == 300)
    #expect(idle(earlier, on: "2026-01-10") == 300)

    let later = ConfigHistory(versions: [
      version(1, idle(240), from: "2026-01-01"), version(2, idle(300), from: "2026-02-01"),
    ])
    #expect(idle(later, on: "2026-01-31") == 240)
    #expect(idle(later, on: "2026-02-01") == 300)
  }

  @Test func aVersionThatLeavesAValueAloneAddsNoEntryForIt() {
    let settings = GlobalSettings.defaults.with(idleAfterSeconds: 300, roundingMode: .nearest)
    let history = ConfigHistory(versions: [
      version(1, idle(240), from: "2026-01-01"), version(2, idle(300), from: "2026-01-10"),
      version(3, document(settings: settings), from: "2026-01-05"),
    ])
    #expect(history.settings.value(on: "2026-01-05").roundingMode == .nearest)
    #expect(idle(history, on: "2026-01-05") == 240)
    #expect(idle(history, on: "2026-01-10") == 300)
  }

  @Test func aValueSetBackToItsDefaultIsAChange() {
    let history = ConfigHistory(versions: [
      version(1, idle(240), from: "2026-01-01"), version(2, idle(180), from: "2026-01-10"),
    ])
    #expect(idle(history, on: "2026-01-09") == 240)
    #expect(idle(history, on: "2026-01-10") == 180)
  }

  @Test func anUndoneVersionCountsForNoDay() {
    let first = version(1, idle(240), from: "2026-01-01")
    let history = ConfigHistory(versions: [first, version(2, idle(300), from: "2026-01-05", undone: true)])
    #expect(history.inForce == first)
    #expect(history.current == first.document)
    #expect(idle(history, on: "2026-01-05") == 240)
  }

  @Test func aVersionAfterAnUndoneOneIsComparedWithTheOneBeforeIt() {
    let same = ConfigHistory(versions: [
      version(1, idle(240), from: "2026-01-01"), version(2, idle(300), from: "2026-01-05", undone: true),
      version(3, idle(300), from: "2026-01-10"),
    ])
    #expect(idle(same, on: "2026-01-09") == 240)
    #expect(idle(same, on: "2026-01-10") == 300)

    let back = ConfigHistory(versions: [
      version(1, idle(240), from: "2026-01-05"), version(2, idle(300), from: "2026-01-06", undone: true),
      version(3, idle(240), from: "2026-01-01"),
    ])
    #expect(idle(back, on: "2026-01-01") == 180)
  }

  @Test func withEveryVersionUndoneTheDefaultsApply() {
    let history = ConfigHistory(versions: [
      version(1, idle(240), from: "2026-01-01", undone: true), version(2, idle(300), from: "2026-01-05", undone: true),
    ])
    #expect(history.inForce == nil)
    #expect(history.current == Config.empty)
    #expect(idle(history, on: "2026-01-10") == 180)
  }

  @Test func namesAndArchiveFlagsCarryNoDay() {
    let renamed = document([client("client-a", name: "New name", archived: true)])
    let history = ConfigHistory(versions: [
      version(1, document([client("client-a", name: "Old name")]), from: "2026-01-01"),
      version(2, renamed, from: "2026-02-01"),
    ])
    #expect(history.current == renamed)
    #expect(history.inForce?.version == 2)
  }

  @Test func theOrderOfTheVersionsGivenDoesNotMatter() {
    let versions = [version(1, idle(240), from: "2026-01-10"), version(2, idle(300), from: "2026-01-05")]
    #expect(ConfigHistory(versions: versions) == ConfigHistory(versions: versions.reversed()))
    #expect(ConfigHistory(versions: versions.reversed()).inForce == versions[1])
    #expect(idle(ConfigHistory(versions: versions.reversed()), on: "2026-01-10") == 300)
  }

  @Test func addingPutsAVersionOnTop() {
    let history = ConfigHistory(versions: [version(1, idle(240), from: "2026-01-01")])
    let more = history.adding(idle(300), appliesFrom: "2026-01-05")
    #expect(more.current == idle(300))
    #expect(more.inForce?.version == 2)
    #expect(idle(more, on: "2026-01-04") == 240)
    #expect(idle(more, on: "2026-01-05") == 300)
    #expect(idle(history, on: "2026-01-05") == 240)

    let first = ConfigHistory(versions: []).adding(idle(300), appliesFrom: "2026-01-05")
    #expect(first.inForce?.version == 1)
    #expect(idle(first, on: "2026-01-05") == 300)
  }

  @Test func anAddedVersionNeverTakesTheNumberOfAnUndoneOne() {
    let history = ConfigHistory(versions: [
      version(1, idle(240), from: "2026-01-01"), version(2, idle(300), from: "2026-01-01", undone: true),
    ])
    #expect(history.adding(idle(360), appliesFrom: "2026-01-05").inForce?.version == 3)
  }

  @Test func withoutAVersionIsTheHistoryAfterItsUndo() {
    let versions = [version(1, idle(240), from: "2026-01-01"), version(2, idle(300), from: "2026-01-05")]
    let history = ConfigHistory(versions: versions)
    #expect(
      history.without(version: 2)
        == ConfigHistory(versions: [versions[0], version(2, idle(300), from: "2026-01-05", undone: true)]))
    #expect(history.without(version: 2).current == idle(240))
    #expect(idle(history.without(version: 2), on: "2026-01-05") == 240)
    #expect(history.without(version: 1).current == idle(300))
    #expect(idle(history.without(version: 1), on: "2026-01-04") == 180)
    #expect(history.without(version: 9) == history)
  }

  @Test func applyingTheLatestVersionFromAnotherDayIsWithoutAndAdding() {
    let history = ConfigHistory(versions: [
      version(1, idle(240), from: "2026-01-01"), version(2, idle(300), from: "2026-01-10"),
    ])
    let preview = history.without(version: 2).adding(idle(300), appliesFrom: "2026-01-05")
    let applied = ConfigHistory(versions: [
      version(1, idle(240), from: "2026-01-01"), version(2, idle(300), from: "2026-01-05"),
    ])
    for day in (1...20).map(RandomConfigs<SystemRandomNumberGenerator>.day) {
      #expect(idle(preview, on: day) == idle(applied, on: day))
    }
  }

  @Test func aHistoryIsEqualToItselfAfterJSON() throws {
    let priced = document([client("client-a", terms(amount(Decimal(string: "100.1234") ?? 0)))])
    let history = ConfigHistory(versions: [
      version(1, priced, from: "2026-01-01"), version(2, idle(300), from: "2026-01-05", undone: true),
    ])
    let decoded = try JSONDecoder().decode(ConfigHistory.self, from: JSONEncoder().encode(history))
    #expect(decoded == history)
    #expect(decoded.settings.value(on: "2026-01-05") == history.settings.value(on: "2026-01-05"))
  }
}
