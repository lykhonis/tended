import Foundation

enum PreferenceKey: String {
  case appearance, menuBarAnimation, reviewedLosses, settingsPane
}

/// The few values the app remembers for its owner.
@MainActor
protocol Preferences: AnyObject {
  func string(for key: PreferenceKey) -> String?
  func store(_ value: String, for key: PreferenceKey)
}

/// The app's own preferences, as macOS keeps them.
final class SystemPreferences: Preferences {
  func string(for key: PreferenceKey) -> String? { UserDefaults.standard.string(forKey: key.rawValue) }
  func store(_ value: String, for key: PreferenceKey) { UserDefaults.standard.set(value, forKey: key.rawValue) }
}

/// Holds for one run only.
final class MemoryPreferences: Preferences {
  private var values: [PreferenceKey: String] = [:]

  func string(for key: PreferenceKey) -> String? { values[key] }
  func store(_ value: String, for key: PreferenceKey) { values[key] = value }
}

extension BuildMode {
  @MainActor var preferences: any Preferences { mayWritePreferences ? SystemPreferences() : MemoryPreferences() }
}
