import Testing
import TrackerConfig
import TrackerCore

@testable import TrackerApp

@MainActor @Suite struct NoticeUndoTests {
  private let bench = NoticeBench()
  private var config: FakeConfigService { bench.config }
  private nonisolated static let locked = SampleError("the store is locked")
  private nonisolated static let second = ConfigOverview.noticed(2, changes: [.rate("100", "110")])
  private nonisolated static let third = ConfigOverview.noticed(3, changes: [.rate("110", "120")])
  private let thirdTakenBack = NoticeWords(
    sign: .undone, text: "Change undone", changes: [ChangeWords(.rate("120", "110"))])

  private func opened(_ overview: ConfigOverview) -> NoticeModel {
    config.overview = overview
    let model = bench.model(isPopoverOpen: true)
    bench.follow(overview, model)
    return model
  }

  private func undo(_ version: Int, _ model: NoticeModel, leaving overview: ConfigOverview) async {
    config.overview = overview
    await model.act(.undoing(version))
    bench.follow(overview, model)
  }

  private func reopen(_ model: NoticeModel) {
    model.popoverClosed()
    model.popoverOpened()
  }

  private func holdUndo(giving result: UndoResult = .undone(.holds(.version))) -> SharedValue<Bool> {
    let isHeld = SharedValue(true)
    config.set {
      $0.undo = {
        while isHeld.value { try await Task.sleep(for: .milliseconds(5)) }
        return result
      }
    }
    return isHeld
  }

  @Test func twoChangesOfOneDayNeedTwoOpenings() async {
    let model = opened(Self.third)
    #expect(model.words?.changes.map(\.sentence) == ["client-a, rate: 110 → 120"])
    await undo(3, model, leaving: Self.second)
    #expect(config.calls == [.undoing(3)])
    #expect(model.takenBackWords == thirdTakenBack && model.words == nil && model.shown != nil)
    await model.act(.undoing(3))
    await model.act(.undoing(2))
    #expect(config.calls == [.undoing(3)])

    reopen(model)
    #expect(model.takenBack == nil && model.takenBackWords == nil)
    #expect(model.words?.changes.map(\.sentence) == ["client-a, rate: 100 → 110"] && model.words?.action == .undoing(2))
    await undo(2, model, leaving: .sample())
    #expect(config.calls == [.undoing(3), .undoing(2)])
    reopen(model)
    #expect(model.words == nil && model.shown == nil)
  }

  @Test func whatWasTakenBackGoesFromTheValueThatIsGoneToTheOneInForce() async {
    let folder = "/clients/client-a/folders"
    let model = opened(
      .noticed(
        3,
        changes: [
          .rate("100", "130"), ConfigChange(path: folder, before: nil, after: "/work/a"),
          ConfigChange(path: folder, before: "/work/b", after: nil),
        ]))
    await undo(3, model, leaving: Self.second)
    #expect(
      model.takenBackWords?.changes.map(\.sentence) == [
        "client-a, rate: 130 → 100", "client-a, folders: /work/a → none", "client-a, folders: none → /work/b",
      ])
    #expect(model.takenBackWords?.changes.map(\.after) == ["100", "none", "/work/b"])
  }

  private func undoTheFirstFile(_ file: UndoneFile, leaving overview: ConfigOverview = .sample()) async -> NoticeModel {
    config.set { $0.undo = { .undone(file) } }
    let model = opened(.noticed(undoLeavesStarter: true))
    await undo(2, model, leaving: overview)
    #expect(model.takenBackWords != nil)
    return model
  }

  @Test(arguments: [
    (UndoneFile.holds(.starter), String?.some("The file now holds the starter file.")), (.holds(.version), nil),
    (.notWritten, nil),
  ])
  func theStarterFileIsSaidWhenTheServiceSaysThatTheFileHoldsIt(file: UndoneFile, detail: String?) async {
    #expect(await undoTheFirstFile(file).takenBackWords?.detail == detail)
  }

  @Test func aLookThatDoesNotKnowTheVersionLeavesTheStarterFileSaid() async {
    let model = await undoTheFirstFile(.holds(.starter))
    for version in [nil, 1, nil] {
      model.took(.sample(versionInForce: version))
      #expect(model.takenBackWords?.detail == "The file now holds the starter file.")
    }
  }

  @Test func theStarterFileIsSaidOnlyOnceItIsWritten() async {
    let model = await undoTheFirstFile(.notWritten, leaving: .sample(fileWriteFailed: true))
    #expect(model.takenBackWords?.detail == nil)
    #expect(model.words?.action == .writeAgain && model.line == .writeFailed)
    for state in [ConfigFileState.missing, .invalid, .conflict] {
      model.took(.sample(state: state))
      #expect(model.takenBackWords != nil && model.takenBackWords?.detail == nil)
    }
    config.overview = .sample()
    config.set { $0.restoreFile = { .restored(.starter) } }
    model.took(.sample(fileWriteFailed: true))
    await model.act(.writeAgain)
    #expect(model.takenBackWords?.detail == "The file now holds the starter file." && model.words == nil)
  }

  @Test func theStarterFileIsNotSaidAfterAnotherEditOfTheFile() async {
    let model = await undoTheFirstFile(.holds(.starter))
    model.took(.sample(versionInForce: 3))
    #expect(model.takenBackWords != nil && model.takenBackWords?.detail == nil)
  }

  @Test func aVersionAfterTheUndoKeepsTheDotUntilItsNoticeShows() async {
    let model = opened(Self.third)
    await undo(3, model, leaving: Self.second)
    #expect(!model.showsDot)
    bench.follow(.noticed(4), model)
    #expect(bench.mark.isUnseen && model.dot == .configurationChanged && model.words == nil)
    model.popoverClosed()
    #expect(model.showsDot)
    model.popoverOpened()
    #expect(model.words?.action == .undoing(4) && !bench.mark.isUnseen && !model.showsDot)
  }

  @Test func whatWasTakenBackShowsAtTheNextOpeningWhenThePopoverClosedDuringTheCall() async {
    let isHeld = holdUndo()
    let model = opened(Self.third)
    config.overview = Self.second
    let acting = Task { await model.act(.undoing(3)) }
    await until { config.calls == [.undoing(3)] }
    model.popoverClosed()
    isHeld.value = false
    await acting.value
    #expect(model.takenBackWords == thirdTakenBack)
    model.popoverOpened()
    #expect(model.takenBackWords == thirdTakenBack && model.words == nil)
    reopen(model)
    #expect(model.takenBack == nil && model.words?.action == .undoing(2))
  }

  @Test(arguments: [Self.second, .sample()])
  func whileTheUndoRunsItsNoticeStaysAndNoOtherBegins(next: ConfigOverview) async {
    let isHeld = holdUndo()
    let model = opened(Self.third)
    let words = model.words
    config.overview = next
    let acting = Task { await model.act(.undoing(3)) }
    await until { config.calls == [.undoing(3)] }
    bench.follow(next, model)
    #expect(model.isActing && model.words == words)
    await model.act(.undoing(3))
    await model.act(.undoing(2))
    #expect(config.calls == [.undoing(3)])
    isHeld.value = false
    await acting.value
    #expect(!model.isActing && model.takenBackWords == thirdTakenBack && model.words == nil)
  }

  @Test func aVersionThatComesWhileTheUndoRunsIsNotTakenForSeen() async {
    let isHeld = holdUndo()
    let model = opened(Self.third)
    config.overview = .noticed(4)
    let acting = Task { await model.act(.undoing(3)) }
    await until { config.calls == [.undoing(3)] }
    bench.follow(.noticed(4), model)
    #expect(bench.mark.isUnseen)
    isHeld.value = false
    await acting.value
    #expect(bench.mark.isUnseen && model.words == nil)
  }

  @Test func aNewerChangeThanTheOneThatWasShownIsNotUndone() async {
    let model = opened(Self.third)
    bench.follow(.noticed(4), model)
    await model.act(.undoing(3))
    await model.act(.undoing(4))
    #expect(config.calls.isEmpty && model.words?.changes.map(\.sentence) == ["client-a, rate: 100 → 110"])
    #expect(model.words?.action == nil)
    reopen(model)
    #expect(model.words?.action == .undoing(4))
  }

  @Test func aPressFromTheWordsBeforeACommentCameUndoesNothing() async {
    let model = opened(.noticed(3))
    bench.follow(.noticed(3, versionInForce: 4), model)
    await model.act(.undoing(3))
    #expect(config.calls.isEmpty && model.words?.caution == nil)
    reopen(model)
    #expect(model.words?.caution == "Undo also takes back the later edits of comments.")
    await model.act(.undo(version: 3, versionInForce: 4))
    #expect(config.calls == [.undo(version: 3, versionInForce: 4)])
  }

  @Test func aCommentThatTheServiceKnewFirstShowsTheCautionAtTheNextOpening() async {
    let model = opened(.noticed(3))
    config.overview = .noticed(3, versionInForce: 4)
    config.set { $0.undo = { .notLatest } }
    await model.act(.undoing(3))
    #expect(config.calls == [.undoing(3)] && model.takenBack == nil)
    #expect(model.banner?.explanation.text == "The configuration changed again. The change was not undone.")
    #expect(model.words?.caution == nil && model.words?.heldBack == "Open this again to undo the change.")
    reopen(model)
    #expect(model.words?.caution == "Undo also takes back the later edits of comments.")
  }

  @Test(arguments: [
    (ConfigOverview.sample(lookProblem: .storeFailed), NoticeWords.Action.tryLook),
    (.sample(fileWriteFailed: true), .writeAgain), (.invalid(), .restore(.broken)),
    (.invalid(versionInForce: nil), .replaceWithStarter(.broken)),
    (.noticed(3, fileWriteFailed: true), .writeAgain),
  ])
  func theNoticeAfterAnActionHasNoUndoUntilTheNextOpening(
    overview: ConfigOverview, action: NoticeWords.Action
  ) async {
    let model = opened(overview)
    config.overview = Self.third
    await model.act(action)
    bench.follow(Self.third, model)
    let calls = config.calls
    #expect(model.words?.changes.map(\.sentence) == ["client-a, rate: 110 → 120"] && model.words?.action == nil)
    await model.act(.undoing(3))
    #expect(config.calls == calls && calls.count == 1)
    reopen(model)
    #expect(model.words?.action == .undoing(3))
  }

  @Test func anActionThatEndsInTheNextOpeningTakesTheUndoFromIt() async {
    let isHeld = SharedValue(true)
    config.set {
      $0.look = { while isHeld.value { try await Task.sleep(for: .milliseconds(5)) } }
    }
    let model = opened(.sample(lookProblem: .storeFailed))
    let acting = Task { await model.act(.tryLook) }
    await until { config.calls == [.look] }
    reopen(model)
    isHeld.value = false
    await acting.value
    bench.follow(Self.third, model)
    #expect(model.words != nil && model.words?.action == nil)
  }

  @Test func aWriteThatFailedAfterTheUndoShowsBelowWhatWasTakenBack() async {
    let model = opened(Self.third)
    let failed = ConfigOverview.noticed(2, changes: [.rate("100", "110")], fileWriteFailed: true)
    await undo(3, model, leaving: failed)
    #expect(model.takenBackWords == thirdTakenBack && model.words?.action == .writeAgain && model.banner == nil)
    #expect(model.dot == .needsOwner)
    config.overview = Self.second
    await model.act(.writeAgain)
    #expect(config.calls == [.undoing(3), .restoreFile(replacing: nil)])
    #expect(model.takenBackWords == thirdTakenBack && model.words == nil)
  }

  private nonisolated static let refusals: [(UndoResult, String)] = [
    (
      .referenced(["client-a"]),
      "client-a is used by a correction, a pin or a saved report. The change cannot be undone."
    ),
    (
      .referenced(["client-a", "client-b"]),
      "client-a, client-b are used by a correction, a pin or a saved report. The change cannot be undone."
    ),
    (.notLatest, "The configuration changed again. The change was not undone."),
    (.fileChanged, "The file was edited. The change was not undone."),
    (.fileInvalid, "The file has an error. The change was not undone."),
    (.fileConflict, "The file was edited before the app could write its change. The change was not undone."),
  ]

  @Test(arguments: refusals)
  func anUndoThatIsRefusedIsSaidAndChangesNothing(result: UndoResult, text: String) async {
    config.set { $0.undo = { result } }
    let model = opened(Self.third)
    let words = model.words
    await model.act(.undoing(3))
    #expect(model.banner == Banner(explanation: Explanation(text: text), isError: true))
    #expect(model.words?.changes == words?.changes && model.words?.action == nil)
    #expect(model.takenBack == nil && bench.reported.value.isEmpty)
    for overview in [ConfigOverview.invalid(), .sample(), Self.second, .sample(fileWriteFailed: true)] {
      model.took(overview)
      #expect(model.banner?.explanation.text == text && model.shown != nil)
    }
    await model.act(.writeAgain)
    #expect(model.banner == nil)
  }

  @Test func aRefusalIsGoneAtTheNextOpening() async {
    config.set { $0.undo = { .notLatest } }
    let model = opened(Self.third)
    await model.act(.undoing(3))
    reopen(model)
    #expect(model.banner == nil && model.words?.action == .undoing(3))
  }

  @Test func anUndoThatThrowsIsSaidAndReportedAndTheNoticeStays() async {
    config.set { $0.undo = { throw Self.locked } }
    let model = opened(Self.third)
    await model.act(.undoing(3))
    #expect(
      model.banner
        == Banner(
          explanation: Explanation(text: "Something went wrong.", technical: "the store is locked"), isError: true))
    #expect(bench.reported.value == [Self.locked])
    #expect(model.line == .notice && model.words != nil && model.takenBack == nil && !model.isActing)
    reopen(model)
    config.set { $0.undo = { .undone(.holds(.version)) } }
    await undo(3, model, leaving: Self.second)
    #expect(model.banner == nil && model.takenBackWords == thirdTakenBack)
  }
}
