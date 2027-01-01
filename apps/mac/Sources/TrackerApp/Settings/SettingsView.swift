import SwiftUI

struct SettingsView: View {
  let model: AppModel

  var body: some View {
    @Bindable var settings = model.settings
    NavigationSplitView(columnVisibility: .constant(.all)) {
      List(SettingsPane.allCases, selection: $settings.pane) { pane in
        Label(pane.title, systemImage: pane.symbol)
      }
      .frame(minWidth: SettingsLook.sidebarWidth, maxWidth: SettingsLook.sidebarWidth)
      .background { SidebarWidth(width: SettingsLook.sidebarWidth) }
      .toolbar(removing: .sidebarToggle)
    } detail: {
      content(of: settings.pane).navigationTitle(settings.pane.title)
    }
    .overlay(alignment: .leading) {
      SidebarEdgeCover()
        .frame(width: SettingsLook.edgeCoverWidth)
        .offset(x: SettingsLook.sidebarWidth - SettingsLook.edgeCoverWidth / 2)
    }
    .frame(width: SettingsLook.width, height: SettingsLook.height)
  }

  @ViewBuilder private func content(of pane: SettingsPane) -> some View {
    switch pane {
    case .general: GeneralPane(model: model)
    case .recording: RecordingPane(model: model)
    }
  }
}
