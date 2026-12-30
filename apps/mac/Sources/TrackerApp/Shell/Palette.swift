import SwiftUI

/// The colours of our own. Each has a value for light and dark, and stronger ones for increased contrast.
enum Palette {
  /// Recording works.
  static let fern = color(
    light: (0.13, 0.50, 0.33), dark: (0.46, 0.87, 0.62), strongLight: (0.04, 0.34, 0.20), strongDark: (0.66, 1, 0.78))
  /// Something needs the owner.
  static let amber = color(
    light: (0.78, 0.44, 0.02), dark: (1, 0.73, 0.32), strongLight: (0.50, 0.25, 0), strongDark: (1, 0.84, 0.55))
  /// A button's surface with the words on it.
  struct Fill {
    let surface: Color
    let words: Color
  }

  static let goAhead = Fill(
    surface: fern,
    words: color(light: (1, 1, 1), dark: (0.04, 0.12, 0.07), strongLight: (1, 1, 1), strongDark: (0, 0, 0)))
  static let needsOwner = Fill(
    surface: color(
      light: (0.99, 0.71, 0.24), dark: (1, 0.73, 0.32), strongLight: (1, 0.76, 0.34), strongDark: (1, 0.84, 0.55)),
    words: color(
      light: (0.20, 0.11, 0), dark: (0.16, 0.09, 0), strongLight: (0, 0, 0), strongDark: (0, 0, 0)))

  /// Colour that comes in from the corner where reading starts.
  static func wash(_ color: Color, radius: CGFloat) -> RadialGradient {
    RadialGradient(
      colors: [color.opacity(0.26), color.opacity(0)], center: .topLeading, startRadius: 0, endRadius: radius)
  }

  /// Paper by day and by night.
  static let page = color(light: (0.98, 0.97, 0.94), dark: (0.11, 0.13, 0.15))
  /// How much of the night there is, from one side of a page to the other.
  static let dusk = LinearGradient(
    stops: [.init(color: .clear, location: 0.35), .init(color: .black, location: 0.75)], startPoint: .leading,
    endPoint: .trailing)
  static let night = LinearGradient(colors: [.black], startPoint: .leading, endPoint: .trailing)

  private typealias RGB = (red: CGFloat, green: CGFloat, blue: CGFloat)

  private static func color(light: RGB, dark: RGB, strongLight: RGB? = nil, strongDark: RGB? = nil) -> Color {
    Color(
      nsColor: NSColor(name: nil) { appearance in
        let names: [NSAppearance.Name] = [
          .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
        ]
        let rgb =
          switch appearance.bestMatch(from: names) {
          case .darkAqua: dark
          case .accessibilityHighContrastAqua: strongLight ?? light
          case .accessibilityHighContrastDarkAqua: strongDark ?? dark
          default: light
          }
        return NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
      })
  }
}

extension RecordingIndicator {
  var color: Color {
    switch self {
    case .checking: .primary
    case .recording, .ready: Palette.fern
    case .notRecording: Palette.amber
    }
  }
}
