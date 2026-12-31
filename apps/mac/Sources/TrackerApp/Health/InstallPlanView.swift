import SwiftUI

struct InstallPlanView: View {
  let model: HealthModel
  let confirmation: HealthModel.Confirmation

  var body: some View {
    ConfirmationSheet(
      title: "\(confirmation.action.verb) the plugin?",
      text: confirmation.action.isReinstall
        ? "This replaces the plugin’s folder in opencode’s configuration."
        : "This adds a plugin folder to opencode’s configuration.",
      verb: confirmation.action.verb, isBusy: model.isChangingPlugin, cancel: model.cancelInstall,
      confirm: model.confirmInstall
    ) {
      PlanFiles(lines: PlanLine.lines(for: confirmation.plan))
    }
  }
}

struct PlanFiles: View {
  let lines: [PlanLine]

  var body: some View {
    DisclosureGroup("Show files") {
      ScrollView {
        LazyVStack(alignment: .leading, spacing: Look.Plan.lineSpacing) {
          ForEach(lines) { line in
            Text(line.name)
              .font(.callout)
              .foregroundStyle(.secondary)
              .textSelection(.enabled)
              .padding(.leading, CGFloat(line.depth) * Look.Plan.indent)
              .help(line.path)
              .accessibilityLabel(line.path)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Look.Plan.lineSpacing)
      }
      .frame(height: Look.Plan.listHeight)
    }
  }
}
