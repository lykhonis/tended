import Foundation
import Testing
import TrackerConfig
import TrackerCore

@testable import TrackerApp

@MainActor @Suite struct NoticeWordsTests {
  private let bench = NoticeBench()
  private let wayOut =
    "Copy your edit, remove the file, wait for the app to write it again, then edit the new file."
  private let textIsLost = "Restoring loses the present text of the file."

  private func words(_ overview: ConfigOverview) -> NoticeWords? { bench.model(showing: overview).words }

  @Test func withNothingToTellThereIsNoLine() {
    let model = bench.model()
    #expect(model.line == nil && model.words == nil && !model.showsDot)
    model.took(.sample())
    #expect(model.line == nil && model.words == nil && !model.showsDot)
  }

  @Test func aFailedStartShowsBeforeEverythingUntilOneSucceeds() async {
    await bench.failStart()
    let model = bench.model(showing: .noticed(state: .conflict, fileWriteFailed: true, lookProblem: .storeFailed))
    #expect(model.line == .startFailed)
    #expect(
      model.words
        == NoticeWords(
          text: "The configuration could not be loaded.", technical: "the folder cannot be written", action: .tryStart))
    #expect(model.words?.action?.title == "Try again")
    await bench.start.start()
    #expect(model.line == .lookProblem(.storeFailed))
  }

  @Test(arguments: [ConfigLookProblem.storeFailed, .fileKeepsChanging])
  func aProblemOfALookOffersToTryAgain(problem: ConfigLookProblem) {
    let words = words(.sample(lookProblem: problem))
    #expect(words == NoticeWords(text: "The configuration file could not be read", action: .tryLook))
    #expect(words?.action?.title == "Try again")
  }

  @Test func aConflictAlwaysShowsTheWayOut() {
    let text = "The file was edited before the app could write its change"
    let plain = words(.conflict())
    #expect(plain == NoticeWords(text: text, detail: wayOut, action: .showFile))
    #expect(plain?.action?.title == "Show in Finder")
    let refused = words(.conflict(issues: [.sample(line: 3), .sample(line: 9, detail: "Another one.")]))
    #expect(
      refused
        == NoticeWords(text: text, issue: "Line 3: The rate is not an amount.", detail: wayOut, action: .showFile))
  }

  @Test(arguments: [
    (Int?.some(1), NoticeWords.Action.restore(.broken), "Restore last valid file"),
    (nil, .replaceWithStarter(.broken), "Replace with starter file"),
  ])
  func anInvalidFileShowsItsFirstErrorAndWhatRestoringLoses(
    versionInForce: Int?, action: NoticeWords.Action, title: String
  ) {
    let marked = words(.invalid(versionInForce: versionInForce))
    #expect(
      marked
        == NoticeWords(
          text: "The configuration file has an error", issue: "Line 12: The rate is not an amount.",
          detail: textIsLost, action: action))
    #expect(action.title == title)
    #expect(words(.invalid(line: nil, versionInForce: versionInForce))?.issue == "The rate is not an amount.")
  }

  @Test func aFileThatCouldNotBeWrittenOffersToWriteItAgain() {
    let words = words(.sample(fileWriteFailed: true))
    #expect(words == NoticeWords(text: "The configuration file could not be written", action: .writeAgain))
    #expect(words?.action?.title == "Write file again")
  }

  @Test(arguments: [("en_GB", "From 15 Jan 2026"), ("en_US", "From Jan 15, 2026")])
  func aNoticeHasItsDayAndEachChangeInItsOrder(locale: String, day: String) {
    let changes = [ConfigChange.rate, ConfigChange(path: "/clients/client-b/rate", before: nil, after: "90")]
    let words = NoticeWords.of(
      .notice, overview: .noticed(changes: changes), startFailure: nil,
      time: LocalTime(locale: Locale(identifier: locale), timeZone: .gmt))
    #expect(
      words
        == NoticeWords(
          text: "Configuration changed", detail: day,
          changes: ["client-a, rate: 100 → 110", "client-b, rate: none → 90"]))
  }

  @Test func twoNoticesOfOneDayAreToldApartByTheirChanges() {
    let model = bench.model(showing: .noticed(2))
    let first = model.words
    model.took(.noticed(3, changes: [ConfigChange(path: "/clients/client-a/rate", before: "110", after: "120")]))
    #expect(first?.detail == model.words?.detail && first?.changes != model.words?.changes)
  }

  @Test func ofTwoCasesTheFirstOfTheLineShows() {
    let model = bench.model(showing: .noticed(state: .conflict, fileWriteFailed: true))
    #expect(model.line == .conflict && model.words?.action == .showFile)
    model.took(.noticed(state: .invalid, fileWriteFailed: true))
    #expect(model.line == .invalidFile(restores: .lastValid) && model.words?.action == .restore(.broken))
    model.took(.noticed(fileWriteFailed: true))
    #expect(model.line == .writeFailed && model.words?.action == .writeAgain)
  }

  @Test func onlyARestoreIsOfferedOnTheLineOfAnInvalidFile() {
    let overviews: [ConfigOverview] = [
      .sample(lookProblem: .storeFailed), .conflict(), .conflict(issues: [.sample(line: 1)]),
      .sample(fileWriteFailed: true), .noticed(),
    ]
    for overview in overviews {
      switch words(overview)?.action {
      case .restore, .replaceWithStarter: Issue.record("\(overview)")
      default: break
      }
    }
  }

  @Test func anActionThatWritesOverTheFileNeverTakesReturn() {
    #expect(
      NoticeWords.Action.samples.filter { !$0.takesReturn } == [
        .restore(.broken), .replaceWithStarter(.broken),
      ])
  }
}
