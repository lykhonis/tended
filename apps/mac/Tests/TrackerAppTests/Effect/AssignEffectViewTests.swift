import SwiftUI
import Testing

@testable import TrackerApp

@MainActor @Suite struct AssignEffectViewTests {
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
    #expect(height(.ready(asked, EffectSample.unchanged)) == height(ofDays: 1))
  }

  @Test func withoutALineTheTimeWithoutAClientStandsAlone() {
    let effect = AssignEffect.Effect(
      lines: [], unassignedBefore: EffectSample.one.unassignedBefore,
      unassignedAfter: EffectSample.one.unassignedAfter)
    #expect(height(.ready(asked, effect)) == height(ofDays: 1) - EffectLook.row - EffectLook.gap)
  }

  @Test func aBannerTakesItsOwnRoom() {
    #expect(height(.idle) == 0 && height(.idle, failure: EffectSample.failure) > 0)
    #expect(height(.ready(asked, EffectSample.one), failure: EffectSample.failure) > height(ofDays: 1))
    #expect(height(.refused(asked, .configChanged)) > 0)
  }
}
