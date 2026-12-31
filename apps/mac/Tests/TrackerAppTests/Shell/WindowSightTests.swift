import AppKit
import SwiftUI
import Testing

@testable import TrackerApp

@MainActor @Suite struct WindowSightTests {
  @Test func itTellsWhenItsWindowIsCoveredAndSeenAgain() {
    let window = SeenWindow()
    var told: [Bool] = []
    let view = SightView()
    view.changed = { told.append($0) }
    window.contentView = view
    window.isSeen = false
    window.isSeen = true
    #expect(told == [false, true])
    window.contentView = nil
    window.isSeen = false
    #expect(told == [false, true])
  }

  @Test func aSignStartsAndStopsBreathing() {
    let bars = BreathingBarsView()
    bars.breathe(true)
    #expect(bars.isBreathing)
    bars.breathe(false)
    #expect(!bars.isBreathing)
  }

  @Test func theClockTicksOnFullSecondsAndNotWhileNobodySeesIt() {
    let start = Date(timeIntervalSinceReferenceDate: 100.4)
    let ticks = EveryFullSecond(isSeen: true).entries(from: start, mode: .normal).prefix(3)
    #expect(ticks.map(\.timeIntervalSinceReferenceDate) == [100, 101, 102])
    #expect(Array(EveryFullSecond(isSeen: false).entries(from: start, mode: .normal)).count == 1)
  }
}

private final class SeenWindow: NSWindow {
  var isSeen = true {
    didSet { NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: self) }
  }

  override var occlusionState: NSWindow.OcclusionState { isSeen ? .visible : [] }

  init() {
    super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
    isReleasedWhenClosed = false
  }
}
