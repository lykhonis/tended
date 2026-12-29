import SwiftUI

/// The day as 48 bars. The more activity a half hour has, the more of the colour its bar takes.
struct ActivityRibbon: View {
  let ribbon: Ribbon
  let indicator: RecordingIndicator
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private static let barsOfSixHours = 12

  var body: some View {
    VStack(alignment: .leading, spacing: Look.Ribbon.labelGap) {
      HStack(alignment: .bottom, spacing: 0) {
        ForEach(ribbon.bars.indices, id: \.self) { index in
          if index > 0 { Spacer(minLength: 0) }
          bar(index)
        }
      }
      hours
    }
    .animation(Look.change(reduceMotion: reduceMotion), value: ribbon)
    .animation(Look.change(reduceMotion: reduceMotion), value: indicator)
    .help(ribbon.sentence)
    .accessibilityRepresentation { Text(ribbon.sentence) }
  }

  private func bar(_ index: Int) -> some View {
    RibbonBar(
      color: indicator == .recording ? Palette.fern : .primary, amount: ribbon.bars[index],
      isQuiet: indicator != .recording, width: Look.Ribbon.bar,
      height: index.isMultiple(of: Self.barsOfSixHours) ? Look.Ribbon.tallHeight : Look.Ribbon.height,
      marker: index == ribbon.current ? .visible : .hidden)
  }

  private var hours: some View {
    HStack(spacing: 0) {
      ForEach(ribbon.labels.indices.dropLast(), id: \.self) { index in
        Text(ribbon.labels[index]).frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .overlay(alignment: .trailing) { Text(ribbon.labels.last ?? "") }
    .font(.caption2)
    .monospacedDigit()
    .foregroundStyle(.secondary)
  }
}
