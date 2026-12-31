import TrackerConfig
import TrackerCore

struct NoticeWords: Equatable {
  enum Action: Hashable {
    case tryStart, tryLook, showFile, writeAgain
    case restore(ConfigFileID)
    case replaceWithStarter(ConfigFileID)

    var title: String {
      switch self {
      case .tryStart, .tryLook: "Try again"
      case .showFile: "Show in Finder"
      case .restore: "Restore last valid file"
      case .replaceWithStarter: "Replace with starter file"
      case .writeAgain: "Write file again"
      }
    }

    var takesReturn: Bool {
      switch self {
      case .tryStart, .tryLook, .showFile, .writeAgain: true
      case .restore, .replaceWithStarter: false
      }
    }
  }

  let text: String
  var issue: String?
  var detail: String?
  var changes: [String] = []
  var technical: String?
  var action: Action?

  static func of(
    _ line: ConfigLine, overview: ConfigOverview, startFailure: Explanation?, time: LocalTime
  ) -> NoticeWords? {
    switch line {
    case .startFailed:
      startFailure.map { NoticeWords(text: $0.text, technical: $0.technical, action: .tryStart) }
    case .lookProblem:
      NoticeWords(text: "The configuration file could not be read", action: .tryLook)
    case .conflict:
      NoticeWords(
        text: "The file was edited before the app could write its change",
        issue: overview.conflict?.issues.first.map(words),
        detail: "Copy your edit, remove the file, wait for the app to write it again, then edit the new file.",
        action: .showFile)
    case .invalidFile(let restored):
      NoticeWords(
        text: "The configuration file has an error", issue: overview.issues.first.map(words),
        detail: "Restoring loses the present text of the file.",
        action: overview.invalidFile.map { action(restoring: restored, replacing: $0) })
    case .writeFailed:
      NoticeWords(text: "The configuration file could not be written", action: .writeAgain)
    case .notice:
      overview.notice.map {
        NoticeWords(
          text: "Configuration changed", detail: "From \(time.day($0.appliesFrom))",
          changes: $0.changes.map(ChangeWords.of))
      }
    }
  }

  private static func words(_ issue: ConfigIssue) -> String {
    issue.mark.map { "Line \($0.line): \(issue.detail)" } ?? issue.detail
  }

  private static func action(restoring text: ConfigLine.RestoredText, replacing file: ConfigFileID) -> Action {
    switch text {
    case .lastValid: .restore(file)
    case .starter: .replaceWithStarter(file)
    }
  }
}
