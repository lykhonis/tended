import AppKit
import SwiftUI
import TrackerCore

// Core Animation, because SwiftUI lays out the whole popover for each frame of its own.
struct MovingBand: NSViewRepresentable {
  @Environment(\.isSeen) private var isSeen

  func makeNSView(context: Context) -> MovingBandView { MovingBandView() }
  func updateNSView(_ view: MovingBandView, context: Context) { view.move(isSeen) }
}

final class MovingBandView: NSView {
  private static let key = "band"
  private let bars = CAShapeLayer()
  private let band = ImportLook.band()

  init() {
    super.init(frame: .zero)
    wantsLayer = true
    bars.mask = band
    layer?.addSublayer(bars)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  override var isFlipped: Bool { true }
  override var wantsUpdateLayer: Bool { true }

  var isMoving: Bool { [band].isAnimated(Self.key) }

  func move(_ moves: Bool) { [band].animate(moves, Self.key) { _ in crossing() } }

  override func layout() {
    super.layout()
    CATransaction.withoutAnimation {
      bars.frame = bounds
      let heights = Array(repeating: Look.Session.stroke, count: ActivityDay.halfHours)
      bars.path = BarsShape(heights: heights).path(in: bounds).cgPath
      band.frame = CGRect(x: 0, y: 0, width: bounds.width * ImportLook.bandPart, height: bounds.height)
    }
    if isMoving {
      move(false)
      move(true)
    }
  }

  override func updateLayer() { bars.fillColor = NSColor(Palette.fern).cgColor }

  private func crossing() -> CAAnimation {
    let crossing = CABasicAnimation(keyPath: "position.x")
    crossing.fromValue = 0
    crossing.toValue = bounds.width
    crossing.duration = ImportLook.bandCrossing
    crossing.autoreverses = true
    crossing.repeatCount = .infinity
    crossing.preferredFrameRateRange = ImportLook.bandRates
    return crossing
  }
}
