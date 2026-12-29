import SwiftUI

/// Everything the app shows: its menu bar item with the popover, and the settings window.
public struct AppScenes: Scene {
  private let model: AppModel
  private let quit: () -> Void

  public init(model: AppModel, quit: @escaping () -> Void) {
    self.model = model
    self.quit = quit
  }

  public var body: some Scene {
    MenuBarExtra {
      PopoverView(model: model, quit: quit)
    } label: {
      // A title is not shown, and VoiceOver would read the name of the symbol instead.
      Image(systemName: model.menuBarIndicator.symbol)
        .accessibilityLabel("\(model.name), \(model.menuBarIndicator.label)")
    }
    .menuBarExtraStyle(.window)

    Settings { SettingsView(model: model) }
      .commands {
        CommandGroup(replacing: .saveItem) {
          Button("Close") { NSApplication.shared.keyWindow?.performClose(nil) }
            .keyboardShortcut("w")
        }
      }
  }
}
