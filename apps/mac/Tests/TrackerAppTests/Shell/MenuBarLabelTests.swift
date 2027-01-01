import AppKit
import Testing

@testable import TrackerApp

@MainActor @Suite struct MenuBarLabelTests {
  private nonisolated static let indicators: [RecordingIndicator] = [.checking, .recording, .ready, .notRecording]

  @Test(arguments: indicators)
  func theDotIsDrawnAndSaidInWords(indicator: RecordingIndicator) {
    let base = NSImage(size: NSSize(width: 18, height: 18))
    let plain = MenuBarLabel(indicator: indicator, dot: nil) { _ in base }
    #expect(plain.symbol == indicator.symbol && plain.dotted == nil)
    #expect(plain.words == indicator.label)
    for (dot, words) in [
      (MenuBarDot.needsOwner, "needs your attention"), (.configurationChanged, "configuration changed"),
    ] {
      let marked = MenuBarLabel(indicator: indicator, dot: dot) { $0 == indicator.symbol ? base : nil }
      #expect(marked.symbol == indicator.symbol && marked.dotted?.size == base.size)
      #expect(marked.words == "\(indicator.label), \(words)")
    }
  }

  @Test(arguments: indicators)
  func aDotThatCannotBeDrawnIsNotToldOf(indicator: RecordingIndicator) {
    let label = MenuBarLabel(indicator: indicator, dot: .needsOwner) { _ in nil }
    #expect(label.dotted == nil)
    #expect(label.words == indicator.label)
  }
}
