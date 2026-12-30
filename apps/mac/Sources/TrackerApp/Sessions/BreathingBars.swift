import AppKit
import SwiftUI

// Core Animation, because SwiftUI lays out the whole popover for each frame of its own.
struct BreathingBars: NSViewRepresentable {
  @Environment(\.isSeen) private var isSeen
  @Environment(\.colorSchemeContrast) private var contrast

  func makeNSView(context: Context) -> BreathingBarsView { BreathingBarsView() }

  func updateNSView(_ view: BreathingBarsView, context: Context) {
    view.shade = RibbonShade(contrast: contrast)
    view.breathe(isSeen)
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: BreathingBarsView, context: Context) -> CGSize? {
    CGSize(width: Look.Session.signWidth, height: Look.Session.sign)
  }
}

final class BreathingBarsView: NSView {
  var shade = RibbonShade(contrast: .standard) {
    didSet {
      guard shade.increasesContrast != oldValue.increasesContrast else { return }
      needsDisplay = true
      if isBreathing {
        breathe(false)
        breathe(true)
      }
    }
  }

  private static let breath: CFTimeInterval = 2.4
  private static let delayPerBar = 0.2 * breath
  private static let faintest = 0.3
  private static let rates = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
  private static let key = "breath"

  private let resting = (0..<3).map { _ in CALayer() }
  private let filled = (0..<3).map { _ in CALayer() }

  init() {
    super.init(frame: .zero)
    wantsLayer = true
    for bar in resting + filled {
      bar.cornerRadius = Look.Ribbon.bar / 2
      layer?.addSublayer(bar)
    }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  var isBreathing: Bool { filled.contains { $0.animation(forKey: Self.key) != nil } }

  func breathe(_ breathes: Bool) {
    guard breathes != isBreathing else { return }
    for (index, bar) in filled.enumerated() {
      if breathes { bar.add(breath(index), forKey: Self.key) } else { bar.removeAnimation(forKey: Self.key) }
    }
  }

  override var wantsUpdateLayer: Bool { true }

  override func layout() {
    super.layout()
    withoutAnimation {
      for bars in [resting, filled] {
        for (index, bar) in bars.enumerated() {
          let x = CGFloat(index) * (Look.Ribbon.bar + Look.Session.signGap)
          bar.frame = CGRect(x: x, y: 0, width: Look.Ribbon.bar, height: bounds.height)
        }
      }
    }
  }

  override func updateLayer() {
    withoutAnimation {
      for bar in resting { bar.backgroundColor = NSColor(.primary.opacity(shade.resting)).cgColor }
      for bar in filled { bar.backgroundColor = NSColor(Palette.fern).cgColor }
    }
  }

  private func withoutAnimation(_ change: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    change()
    CATransaction.commit()
  }

  private func breath(_ index: Int) -> CAAnimation {
    let breath = CABasicAnimation(keyPath: "opacity")
    breath.fromValue = shade.filled(Self.faintest)
    breath.toValue = shade.filled(1)
    breath.duration = Self.breath / 2
    breath.autoreverses = true
    breath.repeatCount = .infinity
    breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    breath.preferredFrameRateRange = Self.rates
    let offsetSharedByAllSigns = CACurrentMediaTime().truncatingRemainder(dividingBy: Self.breath)
    breath.timeOffset = (offsetSharedByAllSigns - Double(index) * Self.delayPerBar + Self.breath)
      .truncatingRemainder(dividingBy: Self.breath)
    return breath
  }
}
