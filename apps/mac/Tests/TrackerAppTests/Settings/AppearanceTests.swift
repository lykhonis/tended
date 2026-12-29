import AppKit
import Testing

@testable import TrackerApp

@MainActor @Suite struct AppearanceTests {
  private let preferences = MemoryPreferences()
  private let applied = SharedValue<[NSAppearance.Name?]>([])

  private func model() -> AppearanceModel {
    AppearanceModel(preferences: preferences) { [applied] appearance in
      let name = appearance?.name
      applied.update { $0.append(name) }
    }
  }

  @Test func withoutAChoiceItFollowsTheSystemAndStoresNothing() {
    let model = model()
    model.apply()
    #expect(model.choice == .auto)
    #expect(applied.value == [nil])
    #expect(preferences.string(for: .appearance) == nil)
  }

  @Test(arguments: [(AppearanceChoice.light, NSAppearance.Name.aqua), (.dark, .darkAqua)])
  func aChoiceAppliesAtOnceAndHoldsOverARestart(choice: AppearanceChoice, name: NSAppearance.Name) {
    model().choice = choice
    #expect(applied.value == [name])
    let restarted = model()
    #expect(restarted.choice == choice)
    restarted.apply()
    #expect(applied.value == [name, name])
  }

  @Test func backOnAutoNoAppearanceIsForced() {
    let model = model()
    model.choice = .dark
    model.choice = .auto
    #expect(applied.value == [.darkAqua, nil])
    #expect(self.model().choice == .auto)
  }

  @Test func anUnknownStoredValueCountsAsAuto() {
    preferences.store("sepia", for: .appearance)
    #expect(model().choice == .auto)
  }

  @Test func eachChoiceHasItsOwnTitle() {
    #expect(AppearanceChoice.allCases.map(\.title) == ["Light", "Dark", "Auto"])
  }
}
