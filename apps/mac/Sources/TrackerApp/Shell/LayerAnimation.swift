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
