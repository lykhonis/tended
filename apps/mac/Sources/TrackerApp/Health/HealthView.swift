import SwiftUI
import TrackerSetup

/// Whether recording works and the one thing to do about it, as a section of a form.
struct HealthView: View {
  let model: HealthModel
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
      if let missing = model.missingEvents {
        DisclosureGroup(missing.sentence) {
          ForEach(missing.reasons) { reason in
            LabeledContent(reason.label) { Text(reason.count).monospacedDigit() }
          }
        }
      }
      ForEach(model.banners) { BannerView(banner: $0, dismiss: model.dismissNotice) }
    }
    // A task of the view would end when the window closes.
    .onAppear { look() }
    // The owner may come back from solving it elsewhere.
    .onChange(of: appearsActive) { if appearsActive { look() } }
    .sheet(isPresented: Binding(get: { model.confirmation != nil }, set: { if !$0 { model.cancelInstall() } })) {
      if let confirmation = model.confirmation { InstallPlanView(model: model, confirmation: confirmation) }
    }
  }

  /// Whoever sees this pane has seen what is missing.
  private func look() {
    Task { await model.review() }
    Task { await model.check() }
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
    .disabled(!model.isPluginChangeEnabled || model.isChangingPlugin)
    .help(model.isPluginChangeEnabled ? "" : Explanation.of(InstallError.outsideSandbox).text)
    if model.status == .unknown {
      Button("Check again") { Task { await model.check() } }
        .disabled(model.isBusy)
    }
  }
}
