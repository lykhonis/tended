import SwiftUI

/// The one action of a view, in a colour of ours on the system's glass.
struct PrimaryButton: View {
  let title: String
  var fill = Palette.needsOwner
  var fills = false
  let action: () -> Void
  @Environment(\.appearsActive) private var appearsActive
  @Environment(\.isEnabled) private var isEnabled

  var body: some View {
    Button(action: action) {
      Text(title)
        .fontWeight(.semibold)
        // The system takes the colour away in a window that is not in front.
        .foregroundStyle(appearsActive && isEnabled ? fill.words : .primary)
        .frame(maxWidth: fills ? .infinity : nil)
    }
    .buttonStyle(.glassProminent)
    .buttonBorderShape(.capsule)
    .tint(fill.surface)
    .keyboardShortcut(.defaultAction)
  }
}

#if DEBUG
  #Preview("Primary button") {
    VStack {
      PrimaryButton(title: "Install plugin…", fills: true) {}.controlSize(.large)
      PrimaryButton(title: "Install", fill: Palette.goAhead) {}
      PrimaryButton(title: "Install") {}.disabled(true)
    }
    .padding()
  }
#endif
