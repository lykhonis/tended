import SwiftUI

struct SessionSign: View {
  let signal: SessionSignal
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ZStack {
      if signal == .running && !reduceMotion {
        BreathingBars().transition(.opacity)
      } else {
        StillSign(signal: signal, height: Look.Session.sign).id(signal).transition(.opacity)
      }
    }
    .frame(width: Look.Session.signWidth, height: Look.Session.sign)
    .animation(Look.change(reduceMotion: reduceMotion), value: signal)
    .accessibilityHidden(true)
  }
}

struct StillSign: View {
  let signal: SessionSignal
  let height: CGFloat
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    let low = height * Look.Session.lowBarPart
    let resting = Color.primary.opacity(
      RibbonShade(contrast: contrast).resting)
    Group {
      switch signal {
      case .running: BarsShape(heights: [height, height, height]).fill(SessionLook.running)
      case .needsOwner:
        BarsShape(heights: [low, low, 0]).fill(resting)
          .overlay { BarsShape(heights: [0, 0, height]).fill(Palette.amber) }
      case .done: BarsShape(heights: [low, low, low]).fill(resting)
      }
    }
    .frame(width: Look.Session.signWidth, height: height)
    .accessibilityHidden(true)
  }
}
