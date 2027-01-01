import Foundation
import Testing
import TrackerCore

@testable import TrackerApp

@Suite struct EffectBlockTests {
  private static let asked = EffectSample.asked
  private static let one = EffectSample.one
  private static let everyState: [AssignEffect.State] = [
    .idle, .loading(asked), .ready(asked, one), .storing(asked, one), .assigned(asked), .reverting(asked),
    .refused(asked, .correctionsChanged),
  ]

  private func block(
    _ state: AssignEffect.State, failure: Explanation? = nil, isAssignPrimary: Bool = true
  ) -> EffectBlock {
    EffectBlock(state, failure: failure, isAssignPrimary: isAssignPrimary, locale: Locale(identifier: "en_GB"))
  }

  private func summary(_ effect: AssignEffect.Effect) throws -> EffectSummary {
    guard case .effect(let summary) = block(.ready(Self.asked, effect)).content else {
      throw SampleError("no effect shows")
    }
    return summary
  }

  @Test func eachStateOffersWhatCanBeDoneInIt() {
    #expect(Self.everyState.map { block($0).actions } == [[], [], [.assign, .cancel], [], [.undo], [], [.cancel]])
    #expect(
      Self.everyState.map { block($0).progress } == [nil, nil, nil, "Assigning", nil, "Undoing", nil])
  }

  @Test func eachStateShowsItsContent() throws {
    let effect = EffectBlock.Content.effect(try summary(Self.one))
    #expect(
      Self.everyState.map { block($0).content } == [
        .nothing, .placeholder, effect, effect, .assigned, .assigned, .nothing,
      ])
  }

  @Test func everyStateButIdleNamesTheSession() {
    #expect(Self.everyState.map { block($0).title } == [nil] + Array(repeating: "Tidy up the tools", count: 6))
    #expect(block(.assigned(EffectSample.asked(title: nil))).title == "Untitled session")
  }

  @Test(arguments: [
    (AssignEffect.Refusal.correctionsChanged, "Assignments changed after this was shown. Nothing was stored."),
    (.configChanged, "The configuration changed after this was shown. Nothing was stored."),
  ])
  func aRefusalSaysWhatChanged(refusal: AssignEffect.Refusal, text: String) {
    let block = block(.refused(Self.asked, refusal))
    #expect(block.banner == Explanation(text: text))
    #expect(block.content == .nothing && block.actions == [.cancel])
  }

  @Test func aFailureShowsInTheStateItLeft() {
    let failure = EffectSample.failure
    for state in [AssignEffect.State.idle, .ready(Self.asked, Self.one), .assigned(Self.asked)] {
      #expect(block(state, failure: failure).banner == failure && block(state).banner == nil)
      #expect(block(state, failure: failure).content == block(state).content)
    }
  }

  @Test func assignIsThePrimaryActionUnlessThePlaceHasAnother() {
    let ready = AssignEffect.State.ready(Self.asked, Self.one)
    #expect(block(ready).primary == .assign && block(ready, isAssignPrimary: false).primary == nil)
    #expect(block(ready, isAssignPrimary: false).actions == [.assign, .cancel])
    #expect(Self.everyState.filter { block($0).primary != nil } == [ready])
  }

  @Test func aLineHasItsDayItsNamesItsHoursAndItsMark() throws {
    let effect = AssignEffect.Effect(
      lines: [
        EffectSample.line(on: "2026-01-09", project: "Website", before: nil, after: (1.5, 0.25)),
        EffectSample.line(on: "2026-01-10", before: (12, 0), after: nil, isInSavedReport: true),
      ],
      unassigned: [
        UnassignedDifference(
          day: "2026-01-10", before: UnassignedTime(attentionSeconds: 5400, agentSeconds: 60),
          after: UnassignedTime(attentionSeconds: 0, agentSeconds: 60))
      ])
    let summary = try summary(effect)
    #expect(summary.rows.map(\.name) == ["Client A, Website", "Client A"])
    #expect(summary.rows.map(\.day) == ["9 Jan 2026", "10 Jan 2026"])
    #expect(summary.rows.map(\.isInSavedReport) == [false, true])
    #expect(
      summary.rows.map { $0.hours.map(\.text) } == [
        ["You 0.00 → 1.50\u{A0}h", "Agents 0.00 → 0.25\u{A0}h"], ["You 12.00 → 0.00\u{A0}h", "Agents 0.00\u{A0}h"],
      ])
    #expect(summary.withoutClient?.figures.map(\.text) == ["You 1h 30m → 0m", "Agents 1m"])
    #expect(summary.withoutClient?.day == "10 Jan 2026")
  }

  private func difference(_ day: LocalDay, _ own: (Int, Int), _ agent: (Int, Int)) -> UnassignedDifference {
    UnassignedDifference(
      day: day, before: UnassignedTime(attentionSeconds: own.0, agentSeconds: agent.0),
      after: UnassignedTime(attentionSeconds: own.1, agentSeconds: agent.1))
  }

  @Test func theTimeWithoutAClientShowsOnlyWhenItChanges() throws {
    let effect = AssignEffect.Effect(lines: Self.one.lines, unassigned: [])
    #expect(try summary(effect).withoutClient == nil)
    #expect(try summary(Self.one).withoutClient != nil)
  }

  @Test(
    arguments: [
      [(90, 70)], [(60, 90), (90, 60)],
    ] as [[(Int, Int)]])
  func timeThatChangesByLessThanTheMinuteShownIsSaidToBeUnchanged(changes: [(Int, Int)]) throws {
    let unassigned = changes.enumerated().map { difference("2026-01-1\($0.offset)", $0.element, (0, 0)) }
    let withoutClient = try #require(try summary(AssignEffect.Effect(lines: [], unassigned: unassigned)).withoutClient)
    #expect(withoutClient.figures.map(\.changes) == [false, false] && !withoutClient.changes)
  }

  @Test func timeThatChangesByTheMinuteShownIsSaidToChange() throws {
    let effect = AssignEffect.Effect(lines: [], unassigned: [difference("2026-01-10", (90, 20), (0, 0))])
    #expect(try #require(try summary(effect).withoutClient).changes)
  }

  @Test func theTimeWithoutAClientIsThatOfTheDaysOnWhichItChangesFromTheFirstToTheLast() throws {
    let effect = AssignEffect.Effect(
      lines: [],
      unassigned: [
        difference("2025-12-29", (600, 0), (0, 0)), difference("2025-12-30", (180, 0), (780, 60)),
        difference("2026-01-02", (60, 0), (0, 0)),
      ])
    let withoutClient = try #require(try summary(effect).withoutClient)
    #expect(withoutClient.day == "29 Dec 2025 – 2 Jan 2026")
    #expect(withoutClient.figures.map(\.text) == ["You 14m → 0m", "Agents 13m → 1m"])
  }

  @Test func aLineOnWhichNoHoursChangeSaysSo() throws {
    let effect = AssignEffect.Effect(
      lines: [
        EffectSample.line(on: "2026-01-09", before: (1.5, 0.25), after: (1.5, 0.25)),
        EffectSample.line(on: "2026-01-10", before: (1.5, 0.25), after: (1.5, 0.5)),
      ], unassigned: Self.one.unassigned)
    #expect(try summary(effect).rows.map(\.hoursChange) == [false, true])
  }

  @Test func hoursAndDaysAreWordedAsInAReport() throws {
    let effect = AssignEffect.Effect(
      lines: [EffectSample.line(on: "2026-02-30", before: nil, after: (0.125, 0))],
      unassigned: Self.one.unassigned)
    let row = try #require(try summary(effect).rows.first)
    #expect(row.hours.first?.text == "You 0.00 → 0.13\u{A0}h" && row.day == "2026-02-30")
  }

  @Test func hoursAreInTheNumbersOfTheViewer() {
    let block = EffectBlock(.ready(Self.asked, Self.one), locale: Locale(identifier: "de_DE"))
    guard case .effect(let summary) = block.content else {
      Issue.record("no effect shows")
      return
    }
    #expect(summary.rows.first?.hours.map(\.text) == ["You 0,00 → 2,75\u{A0}h", "Agents 0,00 → 1,00\u{A0}h"])
  }

  @Test func nothingChangesOnlyWhenNoLineDiffersAndTheTimeWithoutAClientIsTheSame() throws {
    let shorter = AssignEffect.Effect(lines: [], unassigned: Self.one.unassigned)
    let withLine = AssignEffect.Effect(lines: Self.one.lines, unassigned: [])
    #expect(try summary(EffectSample.unchanged).changesNothing)
    #expect(try !summary(shorter).changesNothing && !summary(withLine).changesNothing)
  }
}
