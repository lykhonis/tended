import AppKit

enum MenuBarDot: Equatable {
  case needsOwner, configurationChanged

  var words: String {
    switch self {
    case .needsOwner: "needs your attention"
    case .configurationChanged: "configuration changed"
    }
  }
}

@MainActor
struct MenuBarLabel {
  let symbol: String
  let dotted: NSImage?
  let words: String

  init(
    indicator: RecordingIndicator, dot: MenuBarDot?, image: (String) -> NSImage? = { NSImage(named: $0) }
  ) {
    symbol = indicator.symbol
    let dotted = dot.flatMap { [symbol] _ in image(symbol).map(MenuBarImage.withDot) }
    self.dotted = dotted
    words = [indicator.label, dotted == nil ? nil : dot?.words].compactMap(\.self).joined(separator: ", ")
  }
}
