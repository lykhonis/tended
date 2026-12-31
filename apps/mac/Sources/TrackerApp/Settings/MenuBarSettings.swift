import Observation

@MainActor @Observable
final class MenuBarSettings {
  private enum StoredSwitch: String { case on, off }

  var animates: Bool {
    didSet { preferences.store((animates ? StoredSwitch.on : .off).rawValue, for: .menuBarAnimation) }
  }
  private(set) var reducesMotion: Bool

  private let preferences: any Preferences
  private let reduceMotion: any ReduceMotion

  init(preferences: any Preferences, reduceMotion: any ReduceMotion) {
    self.preferences = preferences
    self.reduceMotion = reduceMotion
    animates = preferences.string(for: .menuBarAnimation) != StoredSwitch.off.rawValue
    reducesMotion = reduceMotion.isOn
    reduceMotion.onChange { [weak self] in self?.followReduceMotion() }
  }

  var showsAnimation: Bool { animates && !reducesMotion }

  private func followReduceMotion() { reducesMotion = reduceMotion.isOn }
}
