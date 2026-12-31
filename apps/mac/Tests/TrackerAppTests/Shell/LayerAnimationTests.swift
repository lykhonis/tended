import QuartzCore
import Testing

@testable import TrackerApp

@MainActor @Suite struct LayerAnimationTests {
  private func breathingAnimations(_ view: BreathingBarsView) throws -> [CABasicAnimation] {
    view.breathe(true)
    let filled = Array((view.layer?.sublayers ?? []).suffix(3))
    return try filled.map { try #require($0.animation(forKey: "breath") as? CABasicAnimation) }
  }

  @Test func theBarsOfARowBreatheInTheirOwnPhaseOfTheSharedBreath() throws {
    let view = BreathingBarsView()
    let animations = try breathingAnimations(view)
    let first = try #require(animations.first)
    #expect(first.keyPath == "opacity")
    #expect(first.duration == 1.2)
    #expect(first.autoreverses && first.repeatCount == .infinity)
    #expect(first.fromValue as? Double == view.shade.filled(0.3))
    #expect(first.toValue as? Double == view.shade.filled(1))
    let offsets = animations.map { $0.timeOffset.truncatingRemainder(dividingBy: 2.4) }
    for (earlier, later) in zip(offsets, offsets.dropFirst()) {
      #expect(abs((earlier - later + 2.4).truncatingRemainder(dividingBy: 2.4) - 0.48) < 0.01)
    }
  }
}
