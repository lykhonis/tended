import Observation
import TrackerConfig

@MainActor @Observable
final class NoticeModel {
  private struct Failure {
    let banner: Banner
    let action: NoticeWords.Action?
  }

  private var failure: Failure?
  private(set) var isActing = false
  private var overview: ConfigOverview?
  private var isPopoverOpen: Bool
  private let config: ReportedConfig
  private let mark: NoticeMark
  private let start: ConfigStart
  private let time: LocalTime
  private let showFile: @MainActor () -> Void

  init(
    config: any ConfigServing, mark: NoticeMark, start: ConfigStart, time: LocalTime, isPopoverOpen: Bool,
    report: @escaping @Sendable (any Error) -> Void = ConfigFailureLog.report,
    showFile: @escaping @MainActor () -> Void
  ) {
    self.config = ReportedConfig(service: config, report: report)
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
    guard let line, let overview else { return nil }
    return .of(line, overview: overview, startFailure: start.failure, time: time)
  }

  func took(_ overview: ConfigOverview) {
    self.overview = overview
    lineMayHaveChanged()
  }

  func popoverOpened() {
    isPopoverOpen = true
    lineMayHaveChanged()
  }

  func popoverClosed() {
    guard isPopoverOpen else { return }
    isPopoverOpen = false
    failure = nil
  }

  func act(_ action: NoticeWords.Action) async {
    guard !isActing, action == words?.action else { return }
    isActing = true
    defer { isActing = false }
    failure = nil
    do {
      try await perform(action)
    } catch {
      show(.of(error), on: action)
    }
  }

  private func perform(_ action: NoticeWords.Action) async throws {
    switch action {
    case .tryStart: await start.start()
    case .tryLook: try await config.look()
    case .showFile: showFile()
    case .restore, .replaceWithStarter, .writeAgain: try await restoreFile()
    }
  }

  private func restoreFile() async throws {
    try await config.restoreFile()
    let overview = await config.service.overview
    took(overview)
    guard overview.fileWriteFailed else { return }
    show(
      Explanation(text: "The file could not be written. Check that the folder can be written."), on: words?.action)
  }

  private func show(_ explanation: Explanation, on action: NoticeWords.Action?) {
    failure = Failure(banner: Banner(explanation: explanation, isError: true), action: action)
    lineMayHaveChanged()
  }

  private func lineMayHaveChanged() {
    if let failure, failure.action != words?.action { self.failure = nil }
    guard isPopoverOpen, line == .notice, let notice = overview?.notice else { return }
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
