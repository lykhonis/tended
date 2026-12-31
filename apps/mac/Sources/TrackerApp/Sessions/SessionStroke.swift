import SwiftUI

struct SessionStroke: View {
  let bars: [Double]
  let signal: SessionSignal
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    // One drawing, because a view for each bar of each row makes every change of the popover slow.
    Canvas { context, size in
      let shade = RibbonShade(isQuiet: signal == .done, contrast: contrast)
      let color = signal == .done ? Color.primary : Palette.fern
      let shape = BarsShape(heights: bars.map { $0 > 0 ? Look.Session.stroke : Look.Session.strokeWithoutWork })
      for (amount, bar) in zip(bars, shape.bars(in: CGRect(origin: .zero, size: size))) {
        context.fill(bar, with: .color(.primary.opacity(shade.resting)))
        if amount > 0 { context.fill(bar, with: .color(color.opacity(shade.filled(amount)))) }
      }
    }
    .frame(height: Look.Session.stroke)
    .accessibilityHidden(true)
  }
}

struct BarsShape: Shape {
  let heights: [CGFloat]

  func path(in rect: CGRect) -> Path { bars(in: rect).reduce(into: Path()) { $0.addPath($1) } }

  func bars(in rect: CGRect) -> [Path] {
    let width = Look.Ribbon.bar
    let step = (rect.width - width) / CGFloat(max(1, heights.count - 1))
    return heights.enumerated().map { index, height in
      let bar = CGRect(x: rect.minX + CGFloat(index) * step, y: rect.maxY - height, width: width, height: height)
      return Path(roundedRect: bar, cornerRadius: min(width, height) / 2)
    }
  }
}
