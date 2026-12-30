import Foundation
import Testing
import TrackerCollect
import TrackerCore

@testable import TrackerApp

@Suite struct ImportWordsTests {
  private func words(_ progress: ImportProgress, _ locale: String = "en_US") -> ImportWords {
    ImportWords(progress, locale: Locale(identifier: locale))
  }

  private func summary(stored: Int) -> ImportSummary {
    ImportSummary(
      range: TimeRange(start: 0, end: 1), sessionsStored: stored, observationsStored: 0, skipped: [:])
  }

  @Test(arguments: [
    ("en_US", "1,312 of 12,400 sessions"), ("de_DE", "1.312 of 12.400 sessions"),
  ])
  func theCountHasTheSeparatorsOfTheLocale(locale: String, count: String) {
    let words = words(.sample(done: 1312, total: 12_400), locale)
    #expect(words.count == count)
    #expect(words.label == count)
    #expect(words.result == nil)
  }

  @Test func whileThereIsNoTotalTheSessionsAreBeingListed() {
    let words = words(.sample(.listing))
    #expect(words.count == nil)
    #expect(words.label == "Listing sessions")
    #expect(words.timeLeft == nil && words.result == nil)
  }

  @Test(arguments: [
    (nil, nil), (0, "Less than a minute left"), (60, "Less than a minute left"), (180, "About 3 min left"),
    (72_000, "About 1,200 min left"),
  ])
  func theTimeLeftIsSaidInMinutes(secondsLeft: Int?, timeLeft: String?) {
    #expect(words(.sample(done: 20, total: 90, secondsLeft: secondsLeft)).timeLeft == timeLeft)
  }

  @Test func anImportThatFinishedSaysHowManySessionsItStored() {
    let words = words(.sample(.finished(summary(stored: 1240), at: 5), done: 1243, total: 1243, skipped: 3))
    #expect(words.result == "1,240 sessions imported")
    #expect(words.count == nil && words.label == nil && words.timeLeft == nil)
  }

  @Test func oneSessionIsNamedAsOne() {
    #expect(words(.sample(total: 1)).count == "0 of 1 session")
    #expect(words(.sample(.finished(summary(stored: 1), at: 5))).result == "1 session imported")
  }

  @Test(arguments: [ImportFailure.nothingToCover, .opencodeFailed, .storeFailed, .stopped])
  func anImportThatFailedSaysSo(failure: ImportFailure) {
    for total in [nil, 90] {
      let words = words(.sample(.failed(failure, at: 5), total: total))
      #expect(words.result == "The import did not finish")
      #expect(words.count == nil && words.label == nil && words.timeLeft == nil)
    }
  }
}
