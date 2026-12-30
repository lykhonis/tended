import SwiftUI

struct ConfirmationSheet<Content: View>: View {
  let title: String
  let text: String
  let verb: String
  var isBusy = false
  let cancel: () -> Void
  let confirm: () async -> Void
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: Look.Plan.spacing) {
      VStack(alignment: .leading, spacing: Look.Popover.lineGap) {
        Text(title)
          .font(Look.Settings.title)
          .accessibilityAddTraits(.isHeader)
        Text(text)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      content
      HStack {
        if isBusy { ProgressView().controlSize(.small).accessibilityLabel("Installing") }
        Spacer()
        Button("Cancel", action: cancel)
          .buttonStyle(.glass)
          .buttonBorderShape(.capsule)
          .keyboardShortcut(.cancelAction)
        PrimaryButton(title: verb, fill: Palette.goAhead) { Task { await confirm() } }
      }
      .controlSize(.large)
      .disabled(isBusy)
    }
    .padding(Look.Plan.padding)
    .frame(width: Look.Plan.width)
  }
}
