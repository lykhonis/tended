import TrackerCore

/// Whether the app records or would, as a symbol. The states differ in shape or in strength, so they need no colour.
enum RecordingIndicator: Equatable {
  case checking, recording, ready, notRecording

  init(_ status: HealthModel.Status) {
    self =
      switch status {
      case .checking: .checking
      case .known(.recording): .recording
      case .known(.ready): .ready
      case .known, .unknown: .notRecording
      }
  }

  /// Whether the day is recorded and nothing needs the owner.
  var isHealthy: Bool { self == .recording || self == .ready }

  var symbol: String {
    switch self {
    case .checking: Look.MenuBarSymbol.checking
    case .recording: Look.MenuBarSymbol.recording
    case .ready: Look.MenuBarSymbol.ready
    case .notRecording: Look.MenuBarSymbol.notRecording
    }
  }

  var label: String {
    switch self {
    case .checking: "Checking"
    case .recording: "Recording"
    case .ready: "Ready"
    case .notRecording: "Not recording"
    }
  }
}
