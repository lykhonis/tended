import Observation
import TrackerConfig

@MainActor @Observable
final class NoticeModel {
  private struct Failure {
    enum End: Equatable {
      case nextPress
      case line(of: NoticeWords.Action?)
    }

    let banner: Banner
    let end: End
  }

  private var failure: Failure?
  private var actionsOfTheOpening: Set<NoticeWords.Action> = []
  private var hasActed = false
  private(set) var isActing = false
  private var undoing: NoticeWords?
  private(set) var takenBack: TakenBack?
  private var overview: ConfigOverview?
  private var isPopoverOpen: Bool
  private let config: ReportedConfig
  let captureReview: CaptureReviewModel
  private let mark: NoticeMark
  private let start: ConfigStart
  private let time: LocalTime
  private let showFile: @MainActor () -> Void

  init(
    config: any ConfigServing, mark: NoticeMark, start: ConfigStart, time: LocalTime, isPopoverOpen: Bool,
    report: @escaping @Sendable (any Error) -> Void = ConfigFailureLog.report,
    showFile: @escaping @MainActor () -> Void
  ) {
    let config = ReportedConfig(service: config, report: report)
    self.config = config
    captureReview = CaptureReviewModel(config: config, time: time)
    self.mark = mark
    self.start = start
    self.time = time
    self.isPopoverOpen = isPopoverOpen
    self.showFile = showFile
    followStart()
  }

  var line: ConfigLine? {
    overview.flatMap { ConfigLine.first(overview: $0, startFailed: start.failure != nil) }
  }

  var dot: MenuBarDot? {
    guard let line else { return nil }
    if line.needsOwner { return .needsOwner }
    return line == .notice && mark.isUnseen ? .configurationChanged : nil
  }

  var showsDot: Bool { dot != nil }

  var banner: Banner? { failure?.banner }

  var words: NoticeWords? {
    if line == nil || line == .notice {
      if let undoing { return undoing }
      if takenBack != nil { return nil }
    }
    guard let words = wordsWithAction else { return nil }
    if let action = words.action, !isOffered(action) { return words.holdingBackTheAction() }
    return words
  }

  private var wordsWithAction: NoticeWords? {
    guard let line, let overview else { return nil }
    return .of(line, overview: overview, startFailure: start.failure, time: time)
  }

  // The second click of a double click lands on whatever took the place of the first button.
  private func isOffered(_ action: NoticeWords.Action) -> Bool {
    if action.takesReturn { return true }
    if case .undo = action, hasActed { return false }
    return actionsOfTheOpening.isSubset(of: [action])
  }

  var takenBackWords: NoticeWords? {
    takenBack?.words(fileIsCurrent: overview?.state == .current && overview?.fileWriteFailed == false)
  }

  var shown: ShownNotice? { ShownNotice(words: words, takenBack: takenBackWords, banner: banner) }

  func took(_ overview: ConfigOverview) {
    if let version = overview.versionInForce { takenBack?.took(versionInForce: version) }
    self.overview = overview
    captureReview.took(overview)
    lineMayHaveChanged()
  }

  func popoverOpened() {
    isPopoverOpen = true
    forgetTheOpening()
    lineMayHaveChanged()
  }

  func popoverClosed() {
    guard isPopoverOpen else { return }
    isPopoverOpen = false
    forgetTheOpening()
    failure = nil
    takenBack = nil
    captureReview.popoverClosed()
  }

  private func forgetTheOpening() {
    actionsOfTheOpening = []
    hasActed = false
  }

  private func acted(_ action: NoticeWords.Action) {
    guard isPopoverOpen else { return }
    actionsOfTheOpening.insert(action)
    hasActed = true
  }

  func act(_ action: NoticeWords.Action) async {
    guard !isActing, let shown = words, action == shown.action else { return }
    isActing = true
    acted(action)
    defer {
      isActing = false
      acted(action)
    }
    failure = nil
    do {
      try await perform(action, shown)
    } catch {
      show(.of(error), until: .line(of: action))
    }
  }

  private func perform(_ action: NoticeWords.Action, _ shown: NoticeWords) async throws {
    switch action {
    case .tryStart: await start.start()
    case .tryLook: try await config.look()
    case .showFile: showFile()
    case .writeAgain: try await restoreFile(replacing: nil)
    case .restore(let file), .replaceWithStarter(let file):
      try await restoreFile(replacing: file)
    case .undo(let version, let versionInForce):
      try await undo(version: version, versionInForce: versionInForce, shown: shown)
    }
  }

  private func restoreFile(replacing file: ConfigFileID?) async throws {
    let result = try await config.restoreFile(replacing: file)
    took(await config.service.overview)
    if case .restored(let text) = result { takenBack?.holdsStarter = text == .starter }
    switch result {
    case .restored: break
    case .fileChanged:
      guard file != nil else { return }
      show(
        Explanation(text: "The file changed before it was restored. Nothing was restored."), until: .nextPress)
    case .writeFailed:
      show(
        Explanation(text: "The file could not be written. Check that the folder can be written."),
        until: .line(of: wordsWithAction?.action))
    }
  }

  private func undo(version: Int, versionInForce: Int, shown: NoticeWords) async throws {
    undoing = shown
    defer {
      undoing = nil
      lineMayHaveChanged()
    }
    let result = try await config.undo(version: version, versionInForce: versionInForce)
    took(await config.service.overview)
    if case .undone(let file) = result {
      takenBack = TakenBack(
        changes: shown.changes, versionInForce: versionInForce, holdsStarter: file == .holds(.starter))
    }
    if let refusal = UndoWords.refusal(result) {
      show(Explanation(text: refusal), until: .nextPress)
    }
  }

  private func show(_ explanation: Explanation, until end: Failure.End) {
    failure = Failure(banner: Banner(explanation: explanation, isError: true), end: end)
    lineMayHaveChanged()
  }

  private func lineMayHaveChanged() {
    let present = wordsWithAction?.action
    if case .line(let action) = failure?.end, action?.isOfTheSameLine(as: present) != true { failure = nil }
    guard isPopoverOpen else { return }
    if let present { actionsOfTheOpening.insert(present) }
    guard line == .notice, undoing == nil, takenBack == nil, let notice = overview?.notice else { return }
    mark.shown(version: notice.version)
  }

  private func followStart() {
    withObservationTracking {
      _ = start.failure
    } onChange: { [weak self] in
      Task { @MainActor [weak self] in
        self?.followStart()
        self?.lineMayHaveChanged()
      }
    }
  }
}
