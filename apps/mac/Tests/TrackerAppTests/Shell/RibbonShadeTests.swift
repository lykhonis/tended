import SwiftUI
import Testing

@testable import TrackerApp

@Suite struct RibbonShadeTests {
  /// Of a half hour with one minute of input.
  private let faintest = 0.32

  @Test func theContrastOfTheViewDecidesWhetherItIsIncreased() {
    #expect(RibbonShade(contrast: .increased).increasesContrast)
    #expect(!RibbonShade(contrast: .standard).increasesContrast && !RibbonShade(contrast: .standard).isQuiet)
    #expect(RibbonShade(isQuiet: true, contrast: .standard).isQuiet)
  }

  @Test func theMarkOfARowIsStrongerWithIncreasedContrast() {
    #expect(RibbonShade(contrast: .standard).mark == 0.06)
    #expect(RibbonShade(contrast: .increased).mark == 0.18)
  }

  @Test func aLittleActivityStandsOutWithIncreasedContrast() {
    let shade = RibbonShade(isQuiet: false, increasesContrast: true)
    #expect(shade.filled(faintest) >= 2 * shade.resting)
    let quieter = RibbonShade(isQuiet: true, increasesContrast: true)
    #expect(quieter.filled(faintest) >= 1.5 * quieter.resting)
  }

  @Test(arguments: [true, false]) func moreActivityIsStronger(increasesContrast: Bool) {
    for isQuiet in [false, true] {
      let shade = RibbonShade(isQuiet: isQuiet, increasesContrast: increasesContrast)
      #expect(shade.filled(0) == 0)
      #expect(shade.filled(faintest) < shade.filled(0.6))
      #expect(shade.filled(0.6) < shade.filled(1))
      #expect(shade.filled(1) <= 1)
    }
  }

  @Test func withoutIncreasedContrastTheBarsKeepTheirStrength() {
    #expect(RibbonShade(isQuiet: false, increasesContrast: false).filled(faintest) == faintest)
    #expect(RibbonShade(isQuiet: true, increasesContrast: false).filled(1) == 0.55)
    #expect(RibbonShade(isQuiet: false, increasesContrast: false).resting == 0.15)
  }
}
