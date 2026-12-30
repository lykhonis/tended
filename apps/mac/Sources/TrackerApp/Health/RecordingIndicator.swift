import TrackerCore

/// Whether the app records or would, as a symbol. The shapes differ, so it needs no colour.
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
    case .checking: Look.Symbol.checking
    case .recording: Look.Symbol.recording
    case .ready: Look.Symbol.ready
    case .notRecording: Look.Symbol.notRecording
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
