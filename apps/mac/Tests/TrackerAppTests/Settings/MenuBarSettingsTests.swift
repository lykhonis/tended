import Testing

@testable import TrackerApp

@MainActor @Suite struct MenuBarSettingsTests {
  private let preferences = MemoryPreferences()
  private let reduceMotion = FakeReduceMotion(isOn: false)

  private func settings() -> MenuBarSettings { MenuBarSettings(preferences: preferences, reduceMotion: reduceMotion) }

  private var stored: String? { preferences.string(for: .menuBarAnimation) }

  @Test func withoutAChoiceItAnimatesAndStoresNothing() {
    let settings = settings()
    #expect(settings.animates && settings.showsAnimation && !settings.reducesMotion)
    #expect(stored == nil)
  }

  @Test func aChoiceIsStoredAtOnceAndHoldsOverARestart() {
    settings().animates = false
    #expect(stored == "off")
    let restarted = settings()
    #expect(!restarted.animates && !restarted.showsAnimation)
    restarted.animates = true
    #expect(stored == "on")
    #expect(settings().animates)
  }

  @Test func anUnknownStoredTextCountsAsOn() {
    preferences.store("sometimes", for: .menuBarAnimation)
    #expect(settings().animates)
  }

  @Test(arguments: [(true, "on"), (false, "off")])
  func reduceMotionShowsOffAndKeepsTheChoice(choice: Bool, text: String) {
    let settings = settings()
    settings.animates = choice
    reduceMotion.isOn = true
    #expect(settings.reducesMotion && !settings.showsAnimation)
    #expect(settings.animates == choice && stored == text)
    reduceMotion.isOn = false
    #expect(!settings.reducesMotion && settings.showsAnimation == choice)
  }

  @Test func reduceMotionThatIsOnAtTheStartCounts() {
    reduceMotion.isOn = true
    let settings = settings()
    #expect(settings.reducesMotion && !settings.showsAnimation && settings.animates)
    #expect(stored == nil)
  }
}
