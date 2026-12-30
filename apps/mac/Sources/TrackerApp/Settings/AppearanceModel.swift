import AppKit
import Observation

enum AppearanceChoice: String, CaseIterable, Identifiable {
  case light, dark, auto

  var id: Self { self }

  var title: String {
    switch self {
    case .light: "Light"
    case .dark: "Dark"
    case .auto: "Auto"
    }
  }

  /// `nil` follows the system.
  fileprivate var appearance: NSAppearance? {
    switch self {
    case .light: NSAppearance(named: .aqua)
    case .dark: NSAppearance(named: .darkAqua)
    case .auto: nil
    }
  }
}

/// How the windows of the app look.
@MainActor @Observable
public final class AppearanceModel {
  var choice: AppearanceChoice {
    didSet {
      preferences.store(choice.rawValue, for: .appearance)
      apply()
    }
  }

  private let preferences: any Preferences
  private let use: (NSAppearance?) -> Void

  /// `use` gives the appearance to every window of the app, `nil` being that of the system.
  init(preferences: any Preferences, use: @escaping (NSAppearance?) -> Void) {
    self.preferences = preferences
    self.use = use
    choice = preferences.string(for: .appearance).flatMap(AppearanceChoice.init) ?? .auto
  }

  public func apply() { use(choice.appearance) }
}
