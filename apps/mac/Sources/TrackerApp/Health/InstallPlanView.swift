import SwiftUI

/// Asks for the confirmation of an install, and shows every folder and file it creates when the owner wants to see them.
struct InstallPlanView: View {
  let model: HealthModel
  let confirmation: HealthModel.Confirmation

  var body: some View {
    VStack(alignment: .leading, spacing: Look.Plan.spacing) {
      VStack(alignment: .leading, spacing: Look.Popover.lineGap) {
        Text("\(confirmation.action.verb) the plugin?")
          .font(Look.Settings.title)
          .accessibilityAddTraits(.isHeader)
        Text(
          confirmation.action.isReinstall
            ? "This replaces the plugin’s folder in opencode’s configuration."
            : "This adds a plugin folder to opencode’s configuration."
        )
        .foregroundStyle(.secondary)
      }
      DisclosureGroup("Show files") {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: Look.Plan.lineSpacing) {
            ForEach(PlanLine.lines(for: confirmation.plan)) { line in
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
      HStack {
        if model.isChangingPlugin { ProgressView().controlSize(.small).accessibilityLabel("Installing") }
        Spacer()
        Button("Cancel", action: model.cancelInstall)
          .buttonStyle(.glass)
          .buttonBorderShape(.capsule)
          .keyboardShortcut(.cancelAction)
        PrimaryButton(title: confirmation.action.verb, fill: Palette.goAhead) { Task { await model.confirmInstall() } }
      }
      .controlSize(.large)
      .disabled(model.isChangingPlugin)
    }
    .padding(Look.Plan.padding)
    .frame(width: Look.Plan.width)
  }
}
