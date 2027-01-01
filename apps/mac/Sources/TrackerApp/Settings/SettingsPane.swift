import Observation

/// A topic of the settings window. A new one needs a case here and its content in `SettingsView`.
enum SettingsPane: String, CaseIterable, Identifiable {
  case general, recording

  var id: Self { self }

  var title: String {
    switch self {
    case .general: "General"
    case .recording: "Recording"
    }
  }

  var symbol: String {
    switch self {
    case .general: Look.Symbol.general
    case .recording: Look.Symbol.recordingPane
    }
  }
}

@MainActor @Observable
final class SettingsModel {
  /// The pane that is shown, or that the window opens with.
  var pane: SettingsPane {
    didSet { preferences.store(pane.rawValue, for: .settingsPane) }
  }

  private let preferences: any Preferences

  init(preferences: any Preferences) {
    self.preferences = preferences
    pane = preferences.string(for: .settingsPane).flatMap(SettingsPane.init) ?? .general
  }
}
