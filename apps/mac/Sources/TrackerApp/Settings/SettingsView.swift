import SwiftUI

struct SettingsView: View {
  let model: AppModel

  var body: some View {
    @Bindable var settings = model.settings
    TabView(selection: $settings.pane) {
      ForEach(SettingsPane.allCases) { pane in
        Tab(pane.title, systemImage: pane.symbol, value: pane) { content(of: pane) }
      }
    }
    .frame(width: Look.Settings.width, height: Look.Settings.height)
  }

  @ViewBuilder private func content(of pane: SettingsPane) -> some View {
    switch pane {
    case .general: GeneralPane(model: model)
    case .recording: RecordingPane(model: model)
    }
  }
}
