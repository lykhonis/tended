import AppKit
import QuartzCore
import Testing

@testable import TrackerApp

@MainActor private final class Button {
  var layer: CALayer?
}

@MainActor @Suite struct MenuBarTickerTests {
  private let layer = CALayer()
  private let ticker: MenuBarTicker

  init() {
    layer.bounds = CGRect(x: 0, y: 0, width: 34, height: 22)
    ticker = MenuBarTicker(layer: { [layer] in layer }, missing: { Issue.record("the layer is there") })
  }

  private var animation: CAKeyframeAnimation? { layer.animation(forKey: "tick") as? CAKeyframeAnimation }

  private func turns(_ animation: CAKeyframeAnimation) -> [CGAffineTransform] {
    (animation.values ?? []).compactMap {
      ($0 as? NSValue).map { CATransform3DGetAffineTransform($0.caTransform3DValue) }
    }
  }

  private func isClose(_ one: CGPoint, _ other: CGPoint) -> Bool {
    hypot(one.x - other.x, one.y - other.y) < 1e-6
  }

  @Test func aStartTurnsTheLayerWithoutEnd() throws {
    ticker.start()
    let animation = try #require(animation)
    #expect(animation.keyPath == "transform" && animation.calculationMode == .linear)
    #expect(animation.duration == 12 && animation.repeatCount == .infinity)
    #expect(turns(animation).count == 109 && animation.keyTimes?.count == 109)
  }

  @Test func aSecondStartLeavesTheAnimation() throws {
    ticker.start()
    let first = try #require(animation)
    ticker.start()
    #expect(animation === first)
    #expect(layer.animationKeys() == ["tick"])
  }

  @Test func aStartPutsBackAnAnimationTheSystemTookOff() {
    ticker.start()
    layer.removeAllAnimations()
    ticker.start()
    #expect(animation?.duration == 12)
  }

  @Test func theLayerItselfIsNotChanged() {
    let (transform, anchorPoint, position) = (layer.transform, layer.anchorPoint, layer.position)
    ticker.start()
    ticker.stop()
    #expect(CATransform3DEqualToTransform(layer.transform, transform))
    #expect(layer.anchorPoint == anchorPoint && layer.position == position)
  }

  @Test(arguments: [CGPoint(x: 0.5, y: 0.5), .zero])
  func aQuarterOfTheTurnIsClockwiseAboutTheCentre(anchorPoint: CGPoint) throws {
    layer.anchorPoint = anchorPoint
    ticker.start()
    let animation = try #require(animation)
    let index = try #require(animation.keyTimes?.firstIndex { abs($0.doubleValue - 0.25) < 1e-9 })
    let turn = turns(animation)[index]
    let centre = CGPoint(x: 34 * (0.5 - anchorPoint.x), y: 22 * (0.5 - anchorPoint.y))
    let above = CGPoint(x: centre.x, y: centre.y + 10)
    let right = CGPoint(x: centre.x + 10, y: centre.y)
    #expect(isClose(centre.applying(turn), centre))
    #expect(isClose(above.applying(turn), right))
  }

  @Test func aStopRunsOutToTheFullTurnFromTheTurnThatShows() throws {
    ticker.start()
    layer.transform = CATransform3DMakeRotation(-.pi / 2, 0, 0, 1)
    ticker.stop()
    let animation = try #require(animation)
    #expect(animation.duration == 0.4 && animation.repeatCount == 0 && animation.isRemovedOnCompletion)
    let first = try #require(turns(animation).first)
    let last = try #require(turns(animation).last)
    #expect(isClose(CGPoint(x: 17, y: 0).applying(first), CGPoint(x: 0, y: -17)))
    #expect(isClose(CGPoint(x: 17, y: 0).applying(last), CGPoint(x: 17, y: 0)))
  }

  @Test func aSecondStopLetsTheLastPieceRun() throws {
    ticker.start()
    ticker.stop()
    let lastPiece = try #require(animation)
    ticker.stop()
    #expect(animation === lastPiece)
  }

  @Test func aStartDuringTheLastPieceTicksAtOnce() {
    ticker.start()
    ticker.stop()
    ticker.start()
    #expect(animation?.duration == 12 && animation?.repeatCount == .infinity)
  }

  @Test func aStopWithoutAStartDoesNothing() {
    ticker.stop()
    #expect(layer.animationKeys() == nil)
  }

  @Test func withoutALayerItIsToldOnceAndLookedForAgain() {
    let button = Button()
    let told = SharedValue(0)
    let ticker = MenuBarTicker(layer: { button.layer }, missing: { told.update { $0 += 1 } })
    ticker.start()
    ticker.start()
    #expect(told.value == 1)
    #expect(layer.animationKeys() == nil)
    button.layer = layer
    ticker.start()
    #expect(animation != nil && told.value == 1)
  }
}
