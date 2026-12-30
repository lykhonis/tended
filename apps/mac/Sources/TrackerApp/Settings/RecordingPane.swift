import SwiftUI

/// A part that follows is one more view with sections of its own, below the health view.
struct RecordingPane: View {
  let model: AppModel

  var body: some View {
    Form {
      switch model.phase {
      case .starting: Section { HealthHeader(indicator: .checking, summary: nil) }
      case .running(let health): HealthView(model: health)
      case .failed(let summary):
        Section {
          HealthHeader(indicator: .notRecording, summary: summary)
          if let detail = summary.detail { ExplanationView(explanation: detail) }
        }
      }
    }
    .formStyle(.grouped)
  }
}
