import SwiftUI

struct PopoverFooter: View {
  let settings: () -> Void
  let quit: () -> Void

  var body: some View {
    HStack {
      Button("Settings…", action: settings)
        .keyboardShortcut(",")
      Spacer()
      Button("Quit", action: quit)
        .keyboardShortcut("q")
    }
    .buttonStyle(QuietButtonStyle())
  }
}

/// Words that come forward under the pointer.
private struct QuietButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View { Words(configuration: configuration) }

  private struct Words: View {
    let configuration: Configuration
    @State private var isPointedAt = false

    var body: some View {
      configuration.label
        .foregroundStyle(isPointedAt || configuration.isPressed ? .primary : .secondary)
        .opacity(configuration.isPressed ? 0.6 : 1)
        .contentShape(.rect)
        .onHover { isPointedAt = $0 }
    }
  }
}
