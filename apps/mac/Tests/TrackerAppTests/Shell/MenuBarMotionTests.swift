import Testing

@testable import TrackerApp

extension MenuBarMotion.Facts {
  static func sample(
    indicator: RecordingIndicator = .recording, agentWorks: Bool = true, animates: Bool = true,
    reducesMotion: Bool = false, isPopoverOpen: Bool = false, showsDot: Bool = false
  ) -> Self {
    Self(
      indicator: indicator, agentWorks: agentWorks, animates: animates, reducesMotion: reducesMotion,
      isPopoverOpen: isPopoverOpen, showsDot: showsDot)
  }
}

@Suite struct MenuBarMotionTests {
  private let frames = MenuBarMotion.keyFrames

  private func degrees(at time: Double) -> Double? { frames.first { abs($0.time - time) < 1e-9 }?.degrees }

  private func isClose(_ one: Double?, _ other: Double) -> Bool { one.map { abs($0 - other) < 1e-9 } ?? false }

  @Test func theSymbolMovesWhenEveryFactAllowsIt() {
    #expect(MenuBarMotion.moves(.sample()) && MenuBarMotion.waitsForAgent(.sample()))
  }

  @Test(arguments: [RecordingIndicator.checking, .ready, .notRecording])
  func itStandsInEveryOtherState(indicator: RecordingIndicator) {
    #expect(!MenuBarMotion.moves(.sample(indicator: indicator)))
    #expect(!MenuBarMotion.waitsForAgent(.sample(indicator: indicator)))
  }

  @Test func itStandsWithoutAnAgentAndWaitsForOne() {
    #expect(!MenuBarMotion.moves(.sample(agentWorks: false)))
    #expect(MenuBarMotion.waitsForAgent(.sample(agentWorks: false)))
  }

  @Test func itStandsWhileTheSwitchIsOff() {
    #expect(!MenuBarMotion.moves(.sample(animates: false)))
    #expect(!MenuBarMotion.waitsForAgent(.sample(animates: false)))
  }

  @Test func itStandsWithReduceMotion() {
    #expect(!MenuBarMotion.moves(.sample(reducesMotion: true)))
    #expect(!MenuBarMotion.waitsForAgent(.sample(reducesMotion: true)))
  }

  @Test func itStandsWhileThePopoverIsOpen() {
    #expect(!MenuBarMotion.moves(.sample(isPopoverOpen: true)))
    #expect(!MenuBarMotion.waitsForAgent(.sample(isPopoverOpen: true)))
  }

  @Test(arguments: [true, false], [true, false])
  func itStandsWhileTheDotShows(agentWorks: Bool, isPopoverOpen: Bool) {
    let facts = MenuBarMotion.Facts.sample(agentWorks: agentWorks, isPopoverOpen: isPopoverOpen, showsDot: true)
    #expect(!MenuBarMotion.moves(facts) && !MenuBarMotion.waitsForAgent(facts))
  }

  @Test func oneTurnGoesFromTheDrawingToTheDrawing() {
    #expect(frames.count == 109)
    #expect(frames.first?.degrees == 0 && frames.first?.time == 0)
    #expect(frames.last?.degrees == 360 && frames.last?.time == 1)
  }

  @Test func eachSecondEndsOnTheNextHourMark() {
    for mark in 0...12 { #expect(isClose(degrees(at: Double(mark) / 12), Double(mark) * 30)) }
  }

  @Test func eachStepIsOverAfterItsPartOfTheSecond() {
    for mark in 0..<12 { #expect(isClose(degrees(at: (Double(mark) + 0.28) / 12), Double(mark + 1) * 30)) }
  }

  @Test func aStepStopsSoftly() {
    let halfOfTheFirstStep = degrees(at: 0.14 / 12)
    #expect(isClose(halfOfTheFirstStep, 26.25))
  }

  @Test func theTimeRisesAndTheTurnNeverGoesBack() {
    for (before, after) in zip(frames, frames.dropFirst()) {
      #expect(before.time < after.time && before.degrees <= after.degrees)
    }
  }

  @Test(arguments: [3.0, 90, 200, 359])
  func theLastPieceGoesOnToTheFullTurn(shown: Double) {
    let frames = MenuBarMotion.lastPiece(from: shown)
    #expect(isClose(frames.first?.degrees, shown) && frames.first?.time == 0)
    #expect(frames.last?.degrees == 360 && frames.last?.time == 1)
    for (before, after) in zip(frames, frames.dropFirst()) {
      #expect(before.time < after.time && before.degrees < after.degrees)
    }
  }

  @Test(arguments: [0, 1e-6])
  func aSymbolThatStandsAsDrawnMakesNoOtherTurn(shown: Double) {
    #expect(MenuBarMotion.lastPiece(from: shown).allSatisfy { $0.degrees == 360 })
  }
}
