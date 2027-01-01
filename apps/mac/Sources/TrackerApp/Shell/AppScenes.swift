import SwiftUI

/// Everything the app shows: its menu bar item with the popover, the window, and the settings window.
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
      let label = MenuBarLabel(
        indicator: model.menuBarIndicator, dot: model.configNotice?.dot)
      // A title is not shown, and VoiceOver would read the name of the image instead.
      (label.dotted.map(Image.init(nsImage:)) ?? Image(label.symbol))
        .accessibilityLabel("\(model.name), \(label.words)")
    }
    .menuBarExtraStyle(.window)

    Window(MainWindow.title, id: MainWindow.id) { MainWindow(model: model) }
      .defaultSize(width: WindowLook.width, height: WindowLook.height)
      .defaultLaunchBehavior(.suppressed)
      .restorationBehavior(.disabled)

    Settings { SettingsView(model: model) }
      .commands {
        CommandGroup(replacing: .saveItem) {
          Button("Close") { NSApplication.shared.keyWindow?.performClose(nil) }
            .keyboardShortcut("w")
        }
      }
  }
}
