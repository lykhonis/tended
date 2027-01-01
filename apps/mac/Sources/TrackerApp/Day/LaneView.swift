import SwiftUI
import TrackerCore

struct LaneView: View, Equatable {
  enum Who { case own, agents }

  let who: Who
  let ranges: [TimeRange]
  let scale: DayScale
  let selected: TimeRange?
  let height: CGFloat
  let block: CGFloat
  @Environment(\.colorSchemeContrast) private var contrast

  nonisolated static func == (one: LaneView, other: LaneView) -> Bool {
    one.who == other.who && one.ranges == other.ranges && one.scale == other.scale && one.selected == other.selected
      && one.height == other.height && one.block == other.block
  }

  var body: some View {
    Canvas { context, size in
      let shade = RibbonShade(contrast: contrast)
      let track = CGRect(x: 0, y: (size.height - DayLook.track) / 2, width: size.width, height: DayLook.track)
      context.fill(Path(track), with: .color(.primary.opacity(shade.resting)))
      if let selected {
        let band = rect(of: selected, in: size, height: size.height)
        context.fill(Path(band), with: .color(Palette.amber.opacity(DayLook.selection)))
        for edge in [band.minX, band.maxX - 1] {
          context.fill(Path(CGRect(x: edge, y: 0, width: 1, height: size.height)), with: .color(Palette.amber))
        }
      }
      context.blendMode = .copy
      for stretch in ranges.united() {
        let block = Path(roundedRect: rect(of: stretch, in: size, height: block), cornerRadius: DayLook.blockRadius)
        context.fill(block, with: .color(color))
      }
    }
    .frame(height: height)
  }

  private var color: Color {
    switch who {
    case .own: Palette.fern
    case .agents: .primary.opacity(contrast == .increased ? DayLook.agentsWithContrast : DayLook.agents)
    }
  }

  private func rect(of range: TimeRange, in size: CGSize, height: CGFloat) -> CGRect {
    let (start, end) = (scale.fraction(of: range.start) * size.width, scale.fraction(of: range.end) * size.width)
    let width = max(end - start, DayLook.shortestBlock)
    return CGRect(x: min(start, size.width - width), y: (size.height - height) / 2, width: width, height: height)
  }
}

struct LanePair: View {
  let row: DayRow
  let own: [TimeRange]
  let agents: [TimeRange]?
  let height: CGFloat
  let block: CGFloat
  let scale: DayScale
  let model: DayModel
  @State private var width: CGFloat = 1

  var body: some View {
    VStack(spacing: 0) {
      lane(.own, own)
      if let agents { lane(.agents, agents) }
    }
    .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = max($0, 1) }
    .contentShape(.rect)
    .onTapGesture { model.select(nil, on: row) }
    .gesture(
      DragGesture(minimumDistance: DayLook.shortestBlock).onChanged { drag in
        model.select(scale.range(from: drag.startLocation.x / width, to: drag.location.x / width), on: row)
      }
    )
    .contextMenu { SelectionActions(model: model, row: row) }
  }

  private func lane(_ who: LaneView.Who, _ ranges: [TimeRange]) -> some View {
    LaneView(who: who, ranges: ranges, scale: scale, selected: selected, height: height, block: block)
      .equatable()
      .accessibilityElement()
      .accessibilityLabel(who == .own ? PlaceWords.you : PlaceWords.agents)
      .accessibilityValue(words(ranges))
  }

  private var selected: TimeRange? { model.selection?.range(on: row) }

  private func words(_ ranges: [TimeRange]) -> String {
    let stretches = ranges.united().map(model.time.span)
    return stretches.isEmpty ? "No time" : stretches.formatted(.list(type: .and, width: .narrow))
  }
}
