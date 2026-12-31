import AppKit
import QuartzCore
import os

@MainActor
protocol MenuBarTicking: AnyObject {
  func start()
  func stop()
}

// Core Animation, because each new image of the item costs several milliseconds of processor time.
final class MenuBarTicker: MenuBarTicking {
  private static let key = "tick"
  private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "tracker", category: "menu-bar")

  private let layer: @MainActor () -> CALayer?
  private let missing: @MainActor () -> Void
  private weak var turned: CALayer?
  private var toldMissing = false

  init(
    layer: @escaping @MainActor () -> CALayer? = MenuBarTicker.layerOfTheItem,
    missing: @escaping @MainActor () -> Void = MenuBarTicker.logMissing
  ) {
    self.layer = layer
    self.missing = missing
  }

  func start() {
    guard let layer = layer() else {
      if !toldMissing { missing() }
      toldMissing = true
      return
    }
    turned = layer
    guard !isTicking(layer) else { return }
    let animation = Self.animation(MenuBarMotion.keyFrames, of: layer, seconds: MenuBarMotion.secondsPerTurn)
    animation.repeatCount = .infinity
    layer.add(animation, forKey: Self.key)
  }

  func stop() {
    guard let turned, isTicking(turned) else { return }
    let frames = MenuBarMotion.lastPiece(from: Self.shownDegrees(of: turned))
    let animation = Self.animation(frames, of: turned, seconds: MenuBarMotion.secondsOfTheLastPiece)
    turned.add(animation, forKey: Self.key)
  }

  private func isTicking(_ layer: CALayer) -> Bool { layer.animation(forKey: Self.key)?.repeatCount == .infinity }

  private static func animation(
    _ frames: [MenuBarMotion.KeyFrame], of layer: CALayer, seconds: CFTimeInterval
  ) -> CAKeyframeAnimation {
    let animation = CAKeyframeAnimation(keyPath: "transform")
    animation.values = frames.map { NSValue(caTransform3D: turn(by: $0.degrees, of: layer)) }
    animation.keyTimes = frames.map { NSNumber(value: $0.time) }
    animation.calculationMode = .linear
    animation.duration = seconds
    return animation
  }

  private static func turn(by clockwiseDegrees: Double, of layer: CALayer) -> CATransform3D {
    let x = layer.bounds.width * (0.5 - layer.anchorPoint.x)
    let y = layer.bounds.height * (0.5 - layer.anchorPoint.y)
    let toTheCentre = CATransform3DMakeTranslation(x, y, 0)
    let turned = CATransform3DRotate(toTheCentre, -clockwiseDegrees * .pi / 180, 0, 0, 1)
    return CATransform3DTranslate(turned, -x, -y, 0)
  }

  private static func shownDegrees(of layer: CALayer) -> Double {
    let shown = (layer.presentation() ?? layer).transform
    let degrees = atan2(-shown.m12, shown.m11) * 180 / .pi
    return degrees < 0 ? degrees + 360 : degrees
  }

  private static func layerOfTheItem() -> CALayer? {
    NSApplication.shared.windows.lazy.compactMap { $0.contentView.flatMap(button)?.layer }.first
  }

  private static func button(in view: NSView) -> NSStatusBarButton? {
    view as? NSStatusBarButton ?? view.subviews.lazy.compactMap(button).first
  }

  private static func logMissing() { logger.error("The button of the menu bar item was not found.") }
}
