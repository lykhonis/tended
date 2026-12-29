import SwiftUI

/// One bar of a ribbon: a resting bar that takes on a colour.
struct RibbonBar: View {
  let color: Color
  /// How much of the colour it takes, from 0 to 1.
  let amount: Double
  var isQuiet = false
  let width: CGFloat
  let height: CGFloat
  /// The dot above the bar. `nil` leaves no room for one.
  var marker: Visibility?
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    let shade = RibbonShade(isQuiet: isQuiet, increasesContrast: contrast == .increased)
    VStack(spacing: Look.Ribbon.markerGap) {
      if let marker {
        Circle()
          .fill(.primary)
          .opacity(marker == .visible ? 1 : 0)
          .frame(width: Look.Ribbon.marker, height: Look.Ribbon.marker)
      }
      ZStack {
        Capsule().fill(.primary.opacity(shade.resting))
        Capsule().fill(color).opacity(shade.filled(amount))
      }
      .frame(width: width, height: height)
    }
    // The marker is wider than its bar.
    .frame(width: width)
  }
}
