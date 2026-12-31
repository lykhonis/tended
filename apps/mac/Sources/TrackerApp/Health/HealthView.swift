import SwiftUI
import TrackerSetup

struct HealthView: View {
  let model: HealthModel
  var skill: SkillState?
  // A task of the view would end when the window closes.
  let look: () -> Void
  let remove: () async -> Void
  @Environment(\.appearsActive) private var appearsActive

  var body: some View {
    Section {
      HealthHeader(
        indicator: RecordingIndicator(model.status), summary: model.summary, lastActivity: model.lastActivity
      ) {
        if model.isBusy {
          ProgressView().controlSize(.small).accessibilityLabel("Checking")
        }
        HealthAction(model: model)
        if isHealthy, canRemove { RemovalButton(model: model, remove: remove) }
      }
      if let detail = model.summary?.detail { ExplanationView(explanation: detail) }
      if let refusal = model.pluginChangeRefusal { ExplanationView(explanation: Explanation(text: refusal)) }
      if let missing = model.missingEvents {
        DisclosureGroup(missing.sentence) {
          ForEach(missing.reasons, id: \.self) { Text($0) }
        }
      }
      ForEach(model.banners) { BannerView(banner: $0, dismiss: model.dismissNotice) }
      if !isHealthy, canRemove { RemovalButton(model: model, remove: remove) }
    }
    .onAppear { look() }
    // The owner may come back from solving it elsewhere.
    .onChange(of: appearsActive) { if appearsActive { look() } }
    .sheet(isPresented: Binding(get: { model.confirmation != nil }, set: { if !$0 { model.cancelInstall() } })) {
      if let confirmation = model.confirmation { InstallPlanView(model: model, confirmation: confirmation) }
    }
  }

  private var isHealthy: Bool { RecordingIndicator(model.status).isHealthy }
  private var canRemove: Bool { model.canRemove(skill: skill) }
}

struct HealthHeader<Trailing: View>: View {
  let indicator: RecordingIndicator
  let summary: RecordingSummary?
  var lastActivity: String?
  @ViewBuilder var trailing: Trailing

  var body: some View {
    HStack(spacing: Look.Settings.gap) {
      RecordingSign(indicator: indicator)
      VStack(alignment: .leading, spacing: Look.Settings.lineGap) {
        Text(summary?.title ?? indicator.label)
          .font(Look.Settings.title)
          .accessibilityAddTraits(.isHeader)
        if summary == nil || lastActivity != nil {
          Text(lastActivity ?? "Last activity today at 10:00")
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .redacted(reason: lastActivity == nil ? .placeholder : [])
            .accessibilityHidden(lastActivity == nil)
        }
      }
      Spacer()
      trailing
    }
  }
}

extension HealthHeader where Trailing == EmptyView {
  init(indicator: RecordingIndicator, summary: RecordingSummary?) {
    self.init(indicator: indicator, summary: summary) { EmptyView() }
  }
}

private struct HealthAction: View {
  let model: HealthModel

  var body: some View {
    if let action = model.pluginAction {
      PrimaryButton(title: "\(action.verb)…") { Task { await model.prepareInstall() } }
        .disabled(model.pluginChangeRefusal != nil || model.isChangingPlugin)
    }
    if model.canCheckAgain {
      Button("Check again") { Task { await model.check() } }
        .disabled(model.isBusy)
    }
  }
}

private struct RemovalButton: View {
  let model: HealthModel
  let remove: () async -> Void
  @State private var asksToRemove = false

  var body: some View {
    Button(HealthModel.Removal.title) { asksToRemove = true }
      .buttonStyle(.borderless)
      .disabled(model.pluginChangeRefusal != nil || model.isChangingPlugin)
      .confirmationDialog("\(HealthModel.Removal.title)?", isPresented: $asksToRemove) {
        Button("Remove", role: .destructive) { Task { await remove() } }
      } message: {
        Text(HealthModel.Removal.message)
      }
  }
}
