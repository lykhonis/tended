import SwiftUI

/// The switch for the start at login, as a section of a form.
struct LoginItemView: View {
  let model: LoginItemModel
  @Environment(\.appearsActive) private var appearsActive

  var body: some View {
    Section {
      Toggle("Start at login", isOn: Binding(get: { model.isOn }, set: { on in Task { await model.turn(on: on) } }))
        .tint(Palette.fern)
        .disabled(!model.isAvailable || model.isChanging)
        .help(model.isAvailable ? "" : "A debug build does not start at login.")
      if model.needsApproval {
        LabeledContent("Allow the app in Login Items") {
          Button("Open settings", action: model.openSettings)
        }
      }
      if let error = model.error { BannerView(banner: Banner(explanation: error, isError: true)) }
    }
    .onAppear { Task { await model.refresh() } }
    // The owner may come back from System Settings.
    .onChange(of: appearsActive) { if appearsActive { Task { await model.refresh() } } }
  }
}
