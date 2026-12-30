import SwiftUI

struct GeneralPane: View {
  let model: AppModel

  var body: some View {
    Form {
      Section("Appearance") { AppearanceView(model: model.appearance) }
      LoginItemView(model: model.login)
    }
    .formStyle(.grouped)
  }
}
