import SwiftUI

struct RecordingPane: View {
  let model: AppModel
  var withoutMotion = false

  var body: some View {
    ScrollViewReader { scroll in
      Form {
        switch model.phase {
        case .starting: Section { HealthHeader(indicator: .checking, summary: nil) }
        case .running(let health):
          if model.running != nil, let skill = model.skill, let history = model.history {
            RunningPane(
              app: model, health: health, skill: skill, history: history, withoutMotion: withoutMotion, scroll: scroll,
              look: look)
          }
        case .failed(let summary):
          Section {
            HealthHeader(indicator: .notRecording, summary: summary)
            if let detail = summary.detail { ExplanationView(explanation: detail) }
          }
        }
      }
      .formStyle(.grouped)
    }
    .onChange(of: model.settings.pane) { look() }
  }

  private func look() { Task { await model.recordingPaneSeen() } }
}

private struct RunningPane: View {
  let app: AppModel
  let health: HealthModel
  let skill: SkillModel
  let history: HistoryImportModel
  let withoutMotion: Bool
  let scroll: ScrollViewProxy
  let look: () -> Void
  @Environment(\.appearsActive) private var appearsActive

  var body: some View {
    HealthView(model: health, skill: skill.state, remove: skill.remove)
      .onAppear { lookAtAll() }
      // The owner may come back from solving it elsewhere.
      .onChange(of: appearsActive) { if appearsActive { lookAtAll() } }
      .onChange(of: isShown) { lookAtSkillAndHistory() }
      .task(id: isShown) { if isShown { await history.follow() } }
    SkillSection(model: skill)
    HistoryImportSection(model: history, withoutMotion: withoutMotion, scroll: scroll)
  }

  private var isShown: Bool { app.settings.pane == .recording }

  private func lookAtAll() {
    look()
    lookAtSkillAndHistory()
  }

  private func lookAtSkillAndHistory() {
    guard isShown else { return }
    Task {
      await history.look()
      await skill.look()
    }
  }
}
