import Foundation
import TrackerConfig
import TrackerCore

@testable import TrackerApp

@MainActor struct NoticeBench {
  static let time = LocalTime(locale: Locale(identifier: "en_GB"), timeZone: .gmt)

  let config = FakeConfigService()
  let mark = NoticeMark()
  let start: ConfigStart
  let fileShown = SharedValue(0)
  let reported = SharedValue<[SampleError]>([])

  init() { start = ConfigStart(service: config) }

  func model(isPopoverOpen: Bool = false, showing overview: ConfigOverview? = nil) -> NoticeModel {
    let model = NoticeModel(
      config: config, mark: mark, start: start, time: Self.time, isPopoverOpen: isPopoverOpen,
      report: { [reported] error in
        if let error = error as? SampleError { reported.update { $0.append(error) } }
      },
      showFile: { [fileShown] in fileShown.value += 1 })
    if let overview { model.took(overview) }
    return model
  }

  func failStart() async {
    config.set { $0.start = { throw SampleError("the folder cannot be written") } }
    await start.start()
    config.set { $0.start = {} }
  }

  func follow(_ overview: ConfigOverview, _ model: NoticeModel) {
    mark.noticed(version: overview.notice?.version)
    model.took(overview)
  }
}

extension ConfigOverview {
  static func noticed(
    _ version: Int = 2, changes: [ConfigChange] = [.rate], versionInForce: Int? = nil,
    undoLeavesStarter: Bool = false, state: ConfigFileState = .current, fileWriteFailed: Bool = false,
    lookProblem: ConfigLookProblem? = nil
  ) -> ConfigOverview {
    .sample(
      state: state, versionInForce: versionInForce ?? version,
      notice: ConfigNotice(
        version: version, changes: changes, appliesFrom: "2026-01-15", undoLeavesStarter: undoLeavesStarter),
      fileWriteFailed: fileWriteFailed, lookProblem: lookProblem)
  }

  static func invalid(
    line: Int? = 12, versionInForce: Int? = 1, file: ConfigFileID = .broken
  ) -> ConfigOverview {
    .sample(
      state: .invalid, issues: [.sample(line: line)], versionInForce: versionInForce,
      invalidFile: file)
  }

  static func conflict(issues: [ConfigIssue] = []) -> ConfigOverview {
    .sample(state: .conflict, conflict: ConfigConflict(file: .broken, changes: [], issues: issues))
  }
}

extension ConfigFileID {
  static let broken = text(sha256: "broken")
  static let older = text(sha256: "older")
}

extension ConfigChange {
  static let rate = rate("100", "110")

  static func rate(_ before: String?, _ after: String?) -> ConfigChange {
    ConfigChange(path: "/clients/client-a/rate", before: before, after: after)
  }
}

extension ConfigIssue {
  static func sample(line: Int?, detail: String = "The rate is not an amount.") -> ConfigIssue {
    ConfigIssue(
      code: .invalidAmount, path: "/clients/client-a/rate", mark: line.map { SourceMark(line: $0, column: 5) },
      detail: detail)
  }
}

extension NoticeWords.Action {
  static let samples = Array(sequence(first: Self.tryStart) { $0.next })

  static func undoing(_ version: Int) -> Self { .undo(version: version, versionInForce: version) }

  private var next: Self? {
    switch self {
    case .tryStart: .tryLook
    case .tryLook: .showFile
    case .showFile: .writeAgain
    case .writeAgain: .restore(.broken)
    case .restore: .replaceWithStarter(.broken)
    case .replaceWithStarter: .undoing(2)
    case .undo: nil
    }
  }
}

extension FakeConfigService.Call {
  static func undoing(_ version: Int) -> Self { .undo(version: version, versionInForce: version) }
}
