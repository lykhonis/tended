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

  @Test func theLatestChangeSkipsVersionsThatChangedNoValue() {
    func latest(_ versions: [ConfigVersion]) -> Int? { ConfigHistory(versions: versions).latestChange?.version.version }
    #expect(latest([]) == nil)
    #expect(latest([version(1, Config.empty, from: "2026-01-01")]) == nil)
    let first = version(1, idle(240), from: "2026-01-01")
    let second = version(2, idle(300), from: "2026-01-02")
    let same = version(3, idle(300), from: "2026-01-03")
    #expect(latest([first]) == 1)
    #expect(latest([first, second, same]) == 2)
    #expect(ConfigHistory(versions: [first, second, same]).latestChange?.version == second)
    #expect(
      ConfigHistory(versions: [first, second, same]).latestChange?.changes
        == Config.changes(from: idle(240), to: idle(300)))
    // Against the version before it that counts.
    let undone = version(2, idle(300), from: "2026-01-02", undone: true)
    #expect(latest([first, undone, same]) == 3)
    #expect(latest([first, undone]) == 1)
    #expect(latest([first, undone, version(3, idle(240), from: "2026-01-03")]) == 1)
  }

  /// It is asked for at every look, and comments can be saved for years.
  @Test func theLatestChangeIsFoundQuicklyBelowManyEqualVersions() {
    let clients = (0..<100).map { client("client-\($0)", terms(amount(100))) }
    let history = ConfigHistory(versions: (1...1_000).map { version($0, document(clients), from: "2026-01-01") })
    var latest: Int?
    let time = ContinuousClock().measure { latest = history.latestChange?.version.version }
    #expect(latest == 1)
    #expect(time < .seconds(1))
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

  /// Version 2 is the latest change, and two versions that change no value follow it: one the same, one in another order.
  private func changeBelowOthers(from day: LocalDay, undone: Bool = false) -> ConfigHistory {
    let (a, b) = (client("client-a"), client("client-b"))
    let settings = GlobalSettings.defaults.with(idleAfterSeconds: 300)
    return ConfigHistory(versions: [
      version(1, document([a, b]), from: "2026-01-01"),
      version(2, document(settings: settings, [a, b]), from: day, undone: undone),
      version(3, document(settings: settings, [a, b]), from: "2026-01-12", undone: undone),
      version(4, document(settings: settings, [b, a]), from: "2026-01-14", undone: undone),
    ])
  }

  @Test(arguments: ["2025-12-01", "2026-01-05", "2026-01-10", "2026-01-13", "2026-02-01"])
  func movingTheLatestChangeGivesOnlyItAnotherDay(day: LocalDay) {
    let moved = changeBelowOthers(from: "2026-01-10").movingLatestChange(to: day)
    #expect(moved == changeBelowOthers(from: day))
    for probe in ["2025-11-30", "2025-12-01", "2026-01-04", "2026-01-05", "2026-01-12", "2026-01-31", "2026-02-01"] {
      #expect(idle(moved, on: probe) == (probe >= day ? 300 : 180), "\(probe)")
    }
  }

  @Test func theEffectOfTheLatestChangeIsTheHistoryAfterItsUndo() {
    let without = changeBelowOthers(from: "2026-01-10").withoutLatestChange()
    #expect(without == changeBelowOthers(from: "2026-01-10", undone: true))
    #expect(without.inForce?.version == 1)
    #expect(idle(without, on: "2026-01-20") == 180)
  }

  @Test func withoutAChangeNothingIsMovedOrLeftOut() {
    for history in [
      ConfigHistory(versions: []), ConfigHistory(versions: [version(1, Config.empty, from: "2026-01-01")]),
      ConfigHistory(versions: [version(1, idle(240), from: "2026-01-01", undone: true)]),
    ] {
      #expect(history.movingLatestChange(to: "2026-01-05") == history)
      #expect(history.withoutLatestChange() == history)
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
