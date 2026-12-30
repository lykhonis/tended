import SwiftUI

/// The recording state in small, as a piece of the ribbon: bars that fill up while the app records, low ones that wait
/// for it, and one that stands out among low ones when something is wrong.
struct RecordingSign: View {
  let indicator: RecordingIndicator
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  struct Bar: Hashable {
    /// How much of the colour it takes, from 0 to 1.
    let amount: Double
    var isLow = false
  }

  private static let filled = [0.3, 0.45, 0.6, 0.8, 1]

  static func bars(_ indicator: RecordingIndicator) -> [Bar] {
    switch indicator {
    case .recording: filled.map { Bar(amount: $0) }
    case .ready: filled.map { _ in Bar(amount: 1, isLow: true) }
    case .checking: filled.map { _ in Bar(amount: 0) }
    case .notRecording: filled.dropLast().map { _ in Bar(amount: 0, isLow: true) } + [Bar(amount: 1)]
    }
  }

  var body: some View {
    HStack(alignment: .bottom, spacing: Look.Sign.gap) {
      let bars = Self.bars(indicator)
      ForEach(bars.indices, id: \.self) { index in
        RibbonBar(
          color: indicator.color, amount: bars[index].amount, width: Look.Sign.bar,
          height: bars[index].isLow ? Look.Sign.lowHeight : Look.Sign.height)
      }
    }
    .frame(height: Look.Sign.height, alignment: .bottom)
    .animation(Look.change(reduceMotion: reduceMotion), value: indicator)
    .accessibilityHidden(true)
  }
}

#if DEBUG
  #Preview("Recording sign") {
    HStack(spacing: 40) {
      ForEach([RecordingIndicator.recording, .ready, .checking, .notRecording], id: \.self) {
        RecordingSign(indicator: $0)
      }
    }
    .padding()
  }
#endif
