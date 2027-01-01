import SwiftUI
import Testing
import TrackerCore
import TrackerReport

@testable import TrackerApp

@MainActor @Suite(.serialized, .oneKeyboard) struct AssignEffectViewTests {
  private let asked = EffectSample.asked

  private func height(_ state: AssignEffect.State, failure: Explanation? = nil) -> CGFloat {
    let view = AssignEffectView(state: state, failure: failure, assign: {}, cancel: {}, undo: {})
      .frame(width: Look.Session.width)
    return NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: Look.Session.width, height: 2000)).height
  }

  private func height(ofDays days: Int) -> CGFloat { height(.ready(asked, EffectSample.effect(of: days))) }

  @Test func whileLoadingThePlaceIsAsHighAsWithOneLine() {
    #expect(height(.loading(asked)) == height(ofDays: 1) && height(ofDays: 1) > EffectLook.row)
  }

  @Test func theListGrowsToItsLargestHeightAndTheRestStaysInView() {
    let rest = height(ofDays: 1) - EffectLook.row
    #expect(rest > EffectLook.row)
    #expect(height(ofDays: 2) == rest + 2 * EffectLook.row)
    #expect(height(ofDays: 9) == rest + EffectLook.largestList)
    #expect(height(ofDays: 50) == height(ofDays: 9))
  }

  @Test func aWriteMovesNothing() {
    #expect(height(.storing(asked, EffectSample.one)) == height(ofDays: 1))
    #expect(height(.assigned(asked)) > 0 && height(.reverting(asked)) == height(.assigned(asked)))
  }

  @Test func whenNothingChangesThePlaceIsAsHighAsWithOneLine() {
    let oneLine = AssignEffect.Effect(lines: EffectSample.one.lines, unassigned: [])
    #expect(height(.ready(asked, EffectSample.unchanged)) == height(.ready(asked, oneLine)))
  }

  @Test func withoutALineTheTimeWithoutAClientStandsAlone() {
    let effect = AssignEffect.Effect(lines: [], unassigned: EffectSample.one.unassigned)
    #expect(height(.ready(asked, effect)) == height(ofDays: 1) - EffectLook.row - EffectLook.gap)
  }

  @Test func aBannerTakesItsOwnRoom() {
    #expect(height(.idle) == 0 && height(.idle, failure: EffectSample.failure) > 0)
    #expect(height(.ready(asked, EffectSample.one), failure: EffectSample.failure) > height(ofDays: 1))
    #expect(height(.refused(asked, .configChanged)) > 0)
  }

  private func words(of state: AssignEffect.State) async -> Set<String> {
    VoiceOver.tell(true)
    let window = NSWindow(
      contentRect: CGRect(x: -20_000, y: -20_000, width: Look.Session.width, height: 400), styleMask: [.borderless],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(
      rootView: AssignEffectView(state: state, failure: nil, assign: {}, cancel: {}, undo: {}))
    window.orderFrontRegardless()
    defer {
      window.close()
      VoiceOver.tell(false)
    }
    var words = Set<String>()
    for _ in 0..<50 where !words.contains("Cancel") {
      try? await Task.sleep(for: .milliseconds(100))
      words = Set(window.accessibleElements.flatMap { [$0.label, $0.value] }.compactMap(\.self))
    }
    return words
  }

  @Test func timeWithoutAClientThatChangesByLessThanTheMinuteShownSaysSoInsteadOfFigures() async throws {
    let change = UnassignedDifference(
      day: "2026-01-10", before: UnassignedTime(attentionSeconds: 90, agentSeconds: 0),
      after: UnassignedTime(attentionSeconds: 70, agentSeconds: 0))
    let effect = AssignEffect.Effect(lines: [], unassigned: [change])
    let shown = await words(of: .ready(asked, effect))
    let day = try #require(DayText.words(change.day, locale: .autoupdatingCurrent))
    #expect(shown.contains("\(PlaceWords.noClient), \(day), Time unchanged"), "\(shown)")
    let changed = await words(of: .ready(asked, EffectSample.one))
    #expect(!changed.contains { $0.contains("Time unchanged") }, "\(changed)")
  }
}
