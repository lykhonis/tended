import SwiftUI

enum SessionLook {
  static let running = LinearGradient(
    colors: [Palette.fern.opacity(0.45), Palette.fern], startPoint: .leading, endPoint: .trailing)

  static func fade(from start: UnitPoint, to end: UnitPoint, isOn: Bool) -> LinearGradient {
    LinearGradient(colors: [.black.opacity(isOn ? 0 : 1), .black], startPoint: start, endPoint: end)
  }
}
