import Foundation
import Testing

func hold(while isHeld: () -> Bool) {
  let end = ContinuousClock.now + .seconds(30)
  while isHeld() {
    guard ContinuousClock.now < end else {
      Issue.record("A held call was not released")
      return
    }
    Thread.sleep(forTimeInterval: 0.005)
  }
}
