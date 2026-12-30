import SwiftUI

/// Whether recording works and the one thing to do about it, as a section of a form.
struct HealthView: View {
  let model: HealthModel
  /// Called when the owner may look at it. A task of the view would end when the window closes.
  let look: () -> Void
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
      }
      if let detail = model.summary?.detail { ExplanationView(explanation: detail) }
      if let refusal = model.pluginChangeRefusal { ExplanationView(explanation: Explanation(text: refusal)) }
      if let missing = model.missingEvents {
        DisclosureGroup(missing.sentence) {
          ForEach(missing.reasons, id: \.self) { Text($0) }
        }
      }
      ForEach(model.banners) { BannerView(banner: $0, dismiss: model.dismissNotice) }
    }
    .onAppear { look() }
    // The owner may come back from solving it elsewhere.
    .onChange(of: appearsActive) { if appearsActive { look() } }
    .sheet(isPresented: Binding(get: { model.confirmation != nil }, set: { if !$0 { model.cancelInstall() } })) {
      if let confirmation = model.confirmation { InstallPlanView(model: model, confirmation: confirmation) }
    }
  }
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

/// The one action that fits the state.
private struct HealthAction: View {
  let model: HealthModel
  @State private var asksToRemove = false

  var body: some View {
    Group {
      if let action = model.pluginAction {
        PrimaryButton(title: "\(action.verb)…") { Task { await model.prepareInstall() } }
      } else if model.canRemovePlugin {
        Button("Remove…") { asksToRemove = true }
          .buttonStyle(.borderless)
          .confirmationDialog("Remove the plugin from opencode?", isPresented: $asksToRemove) {
            Button("Remove", role: .destructive) { Task { await model.removePlugin() } }
          } message: {
            Text("Recording stops. What was recorded stays.")
          }
      }
    }
    .disabled(model.pluginChangeRefusal != nil || model.isChangingPlugin)
    if model.canCheckAgain {
      Button("Check again") { Task { await model.check() } }
        .disabled(model.isBusy)
    }
  }
}
