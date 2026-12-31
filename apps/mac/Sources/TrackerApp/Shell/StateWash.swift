import SwiftUI

/// The colour of the state, coming in from the corner of the headline.
struct StateWash: View {
  let indicator: RecordingIndicator
  let radius: CGFloat
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  var body: some View {
    if !reduceTransparency {
      Palette.wash(indicator.color, radius: radius)
        .opacity(indicator == .checking ? 0 : 1)
        .animation(Look.change(reduceMotion: reduceMotion), value: indicator)
        .accessibilityHidden(true)
    }
  }
}
