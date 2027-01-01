import Testing
import TrackerConfig

@testable import TrackerApp

@Suite struct ConfigLineTests {
  static let notice = ConfigNotice(version: 1, changes: [], appliesFrom: "2026-01-15", undoLeavesStarter: false)

  @Test func anOverviewWithNothingToTellHasNoLine() {
    #expect(ConfigLine.first(overview: .sample(), startFailed: false) == nil)
    #expect(ConfigLine.first(overview: .sample(state: .missing), startFailed: false) == nil)
    #expect(ConfigLine.first(overview: .sample(fileDiffersFromAppLayout: true), startFailed: false) == nil)
  }

  @Test func aStartThatFailedHasALine() {
    #expect(ConfigLine.first(overview: .sample(), startFailed: true) == .startFailed)
  }

  @Test(arguments: [ConfigLookProblem.storeFailed, .fileKeepsChanging])
  func aLookThatDidNotSettleHasALine(problem: ConfigLookProblem) {
    #expect(ConfigLine.first(overview: .sample(lookProblem: problem), startFailed: false) == .lookProblem(problem))
  }

  @Test func aConflictHasALine() {
    #expect(ConfigLine.first(overview: .sample(state: .conflict), startFailed: false) == .conflict)
  }

  @Test(arguments: [(nil, ConfigLine.RestoredText.starter), (4, .lastValid)])
  func anInvalidFileSaysWhatWouldReplaceIt(versionInForce: Int?, restored: ConfigLine.RestoredText) {
    let overview = ConfigOverview.sample(state: .invalid, versionInForce: versionInForce)
    #expect(ConfigLine.first(overview: overview, startFailed: false) == .invalidFile(restores: restored))
  }

  @Test func aFileThatCouldNotBeWrittenHasALine() {
    #expect(ConfigLine.first(overview: .sample(fileWriteFailed: true), startFailed: false) == .writeFailed)
  }

  @Test func aNoticeHasALine() {
    #expect(ConfigLine.first(overview: .sample(notice: Self.notice), startFailed: false) == .notice)
  }

  @Test func aChangeThatWidenedTheRecordingHasALine() {
    #expect(
      ConfigLine.first(overview: .sample(captureWidenings: [.windows(1)]), startFailed: false) == .captureWidened)
  }

  @Test func ofTwoCasesTheEarlierOneIsGiven() {
    func first(
      _ state: ConfigFileState = .current, writeFailed: Bool = true, widened: Bool = true,
      _ problem: ConfigLookProblem? = nil,
      startFailed: Bool = false
    ) -> ConfigLine? {
      ConfigLine.first(
        overview: .sample(
          state: state, notice: Self.notice, fileWriteFailed: writeFailed, lookProblem: problem,
          captureWidenings: widened ? [.windows(1)] : []),
        startFailed: startFailed)
    }
    #expect(first(.conflict, .storeFailed, startFailed: true) == .startFailed)
    #expect(first(.conflict, .storeFailed) == .lookProblem(.storeFailed))
    #expect(first(.invalid, .fileKeepsChanging) == .lookProblem(.fileKeepsChanging))
    #expect(first(.conflict) == .conflict)
    #expect(first(.invalid) == .invalidFile(restores: .lastValid))
    #expect(first() == .writeFailed)
    #expect(first(writeFailed: false) == .captureWidened)
    #expect(first(writeFailed: false, widened: false) == .notice)
  }

  @Test func everyLineButTheNoticeNeedsTheOwner() {
    #expect(ConfigLine.startFailed.needsOwner)
    #expect(ConfigLine.lookProblem(.storeFailed).needsOwner)
    #expect(ConfigLine.lookProblem(.fileKeepsChanging).needsOwner)
    #expect(ConfigLine.conflict.needsOwner)
    #expect(ConfigLine.invalidFile(restores: .starter).needsOwner)
    #expect(ConfigLine.invalidFile(restores: .lastValid).needsOwner)
    #expect(ConfigLine.writeFailed.needsOwner)
    #expect(ConfigLine.captureWidened.needsOwner)
    #expect(!ConfigLine.notice.needsOwner)
  }
}
