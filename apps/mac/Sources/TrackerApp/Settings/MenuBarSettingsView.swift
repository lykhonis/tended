import SwiftUI

struct MenuBarSettingsView: View {
  let model: MenuBarSettings

  var body: some View {
    Section("Menu bar") {
      Toggle(
        "Animate while an agent works",
        isOn: Binding(get: { model.showsAnimation }, set: { model.animates = $0 })
      )
      .tint(Palette.fern)
      .disabled(model.reducesMotion)
      .help(model.reducesMotion ? "Off while Reduce Motion is on in System Settings." : "")
    }
  }
}

#if DEBUG
  private final class PreviewReduceMotion: ReduceMotion {
    let isOn: Bool

    init(isOn: Bool) { self.isOn = isOn }

    func onChange(_ changed: @escaping @MainActor () -> Void) {}
  }

  #Preview("Menu bar") {
    Form {
      ForEach([false, true], id: \.self) { isOn in
        MenuBarSettingsView(
          model: MenuBarSettings(preferences: MemoryPreferences(), reduceMotion: PreviewReduceMotion(isOn: isOn)))
      }
    }
    .formStyle(.grouped)
    .frame(width: Look.Settings.width)
  }
#endif
