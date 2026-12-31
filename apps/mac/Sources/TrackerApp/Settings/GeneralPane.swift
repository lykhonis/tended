import SwiftUI

struct GeneralPane: View {
  let model: AppModel

  var body: some View {
    Form {
      Section("Appearance") { AppearanceView(model: model.appearance) }
      MenuBarSettingsView(model: model.menuBar)
      LoginItemView(model: model.login)
    }
    .formStyle(.grouped)
  }
}
