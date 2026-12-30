import TrackerCore

/// Whether the app records, as a symbol. The shapes differ, so it needs no colour.
enum RecordingIndicator: Equatable {
  case checking, recording, notRecording

  init(_ status: HealthModel.Status) {
    self =
      switch status {
      case .checking: .checking
      case .known(.recording): .recording
      case .known, .unknown: .notRecording
      }
  }

  var symbol: String {
    switch self {
    case .checking: Look.Symbol.checking
    case .recording: Look.Symbol.recording
    case .notRecording: Look.Symbol.notRecording
    }
  }

  var label: String {
    switch self {
    case .checking: "Checking"
    case .recording: "Recording"
    case .notRecording: "Not recording"
    }
  }
}
