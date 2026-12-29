import SwiftUI

/// The recording state in small, as a piece of the ribbon: bars that fill up while the app records, and one that stands
/// out among low ones when it does not.
struct RecordingSign: View {
  let indicator: RecordingIndicator
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private static let filled = [0.3, 0.45, 0.6, 0.8, 1]

  var body: some View {
    HStack(alignment: .bottom, spacing: Look.Sign.gap) {
      ForEach(Self.filled.indices, id: \.self) { index in
        let isLast = index == Self.filled.count - 1
        RibbonBar(
          color: indicator.color, amount: amount(index, isLast), width: Look.Sign.bar,
          height: indicator == .notRecording && !isLast ? Look.Sign.lowHeight : Look.Sign.height)
      }
    }
    .frame(height: Look.Sign.height, alignment: .bottom)
    .animation(Look.change(reduceMotion: reduceMotion), value: indicator)
    .accessibilityHidden(true)
  }

  private func amount(_ index: Int, _ isLast: Bool) -> Double {
    switch indicator {
    case .recording: Self.filled[index]
    case .notRecording: isLast ? 1 : 0
    case .checking: 0
    }
  }
}

#if DEBUG
  #Preview("Recording sign") {
    HStack(spacing: 40) {
      ForEach([RecordingIndicator.recording, .checking, .notRecording], id: \.self) { RecordingSign(indicator: $0) }
    }
    .padding()
  }
#endif
