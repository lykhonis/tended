import QuartzCore

extension CATransaction {
  static func withoutAnimation(_ change: () -> Void) {
    begin()
    setDisableActions(true)
    change()
    commit()
  }
}

extension Array where Element: CALayer {
  func isAnimated(_ key: String) -> Bool { contains { $0.animation(forKey: key) != nil } }

  func animate(_ isOn: Bool, _ key: String, with animation: (Int) -> CAAnimation) {
    guard isOn != isAnimated(key) else { return }
    for (index, layer) in enumerated() {
      if isOn { layer.add(animation(index), forKey: key) } else { layer.removeAnimation(forKey: key) }
    }
  }
}

enum Breath {
  static let seconds: CFTimeInterval = 2.4
  static let rates = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)

  static func animation(from: Double, to: Double, delayedBy delay: CFTimeInterval = 0) -> CABasicAnimation {
    let breath = CABasicAnimation(keyPath: "opacity")
    breath.fromValue = from
    breath.toValue = to
    breath.duration = seconds / 2
    breath.autoreverses = true
    breath.repeatCount = .infinity
    breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    breath.preferredFrameRateRange = rates
    breath.timeOffset = sharedOffset(delayedBy: delay)
    return breath
  }

  static func sharedOffset(of seconds: CFTimeInterval = Breath.seconds, delayedBy delay: CFTimeInterval = 0)
    -> CFTimeInterval
  {
    (CACurrentMediaTime().truncatingRemainder(dividingBy: seconds) - delay + seconds)
      .truncatingRemainder(dividingBy: seconds)
  }
}
