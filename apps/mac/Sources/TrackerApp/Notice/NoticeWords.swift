import TrackerConfig
import TrackerCore

struct NoticeWords: Equatable {
  enum Sign { case needsOwner, changed, undone }

  enum Action: Hashable {
    case tryStart, tryLook, showFile, writeAgain
    case restore(ConfigFileID)
    case replaceWithStarter(ConfigFileID)
    case undo(version: Int, versionInForce: Int)

    var title: String {
      switch self {
      case .tryStart, .tryLook: "Try again"
      case .showFile: "Show in Finder"
      case .restore: "Restore"
      case .replaceWithStarter: "Replace"
      case .writeAgain: "Write again"
      case .undo: "Undo"
      }
    }

    var label: String {
      switch self {
      case .tryStart, .tryLook, .showFile, .undo: title
      case .restore: "Restore last valid file"
      case .replaceWithStarter: "Replace with starter file"
      case .writeAgain: "Write file again"
      }
    }

    var whenItIsOffered: String? {
      switch self {
      case .tryStart, .tryLook, .showFile, .writeAgain: nil
      case .restore: "Open this again to restore the file."
      case .replaceWithStarter: "Open this again to replace the file."
      case .undo: "Open this again to undo the change."
      }
    }

    func isOfTheSameLine(as other: Action?) -> Bool {
      if case .undo(let version, _) = self, case .undo(let otherVersion, _) = other { return version == otherVersion }
      return self == other
    }

    var takesReturn: Bool {
      switch self {
      case .tryStart, .tryLook, .showFile, .writeAgain: true
      case .restore, .replaceWithStarter, .undo: false
      }
    }
  }

  let sign: Sign
  let text: String
  var issue: String?
  var detail: String?
  var advice: String?
  var changes: [ChangeWords] = []
  var technical: String?
  var caution: String?
  var action: Action?
  var heldBack: String?

  func holdingBackTheAction() -> NoticeWords {
    var words = self
    words.heldBack = action?.whenItIsOffered
    words.action = nil
    words.caution = nil
    return words
  }

  static func of(
    _ line: ConfigLine, overview: ConfigOverview, startFailure: Explanation?, time: LocalTime
  ) -> NoticeWords? {
    switch line {
    case .startFailed:
      startFailure.map { NoticeWords(sign: .needsOwner, text: $0.text, technical: $0.technical, action: .tryStart) }
    case .lookProblem:
      NoticeWords(sign: .needsOwner, text: "Configuration not read", action: .tryLook)
    case .conflict:
      NoticeWords(
        sign: .needsOwner, text: "Configuration conflict",
        issue: overview.conflict?.issues.first.map(words),
        advice: "The file was edited before the app could write its change. "
          + "Copy your edit, remove the file, wait for the app to write it again, then edit the new file.",
        action: .showFile)
    case .invalidFile(let restored):
      NoticeWords(
        sign: .needsOwner, text: "Configuration error", issue: overview.issues.first.map(words),
        caution: "Restoring loses the present text of the file.",
        action: overview.invalidFile.map { action(restoring: restored, replacing: $0) })
    case .writeFailed:
      NoticeWords(sign: .needsOwner, text: "Configuration not written", action: .writeAgain)
    case .captureWidened: nil
    case .notice:
      overview.notice.map {
        NoticeWords(
          sign: .changed, text: "Configuration changed", detail: "From \(time.day($0.appliesFrom))",
          changes: $0.changes.map(ChangeWords.init),
          caution: caution($0, versionInForce: overview.versionInForce),
          action: undo($0, versionInForce: overview.versionInForce))
      }
    }
  }

  private static func words(_ issue: ConfigIssue) -> String {
    issue.mark.map { "Line \($0.line): \(issue.detail)" } ?? issue.detail
  }

  private static func caution(_ notice: ConfigNotice, versionInForce: Int?) -> String? {
    versionInForce.flatMap { UndoWords.caution(notice, versionInForce: $0) }
  }

  private static func undo(_ notice: ConfigNotice, versionInForce: Int?) -> Action? {
    versionInForce.map { .undo(version: notice.version, versionInForce: $0) }
  }

  private static func action(restoring text: ConfigLine.RestoredText, replacing file: ConfigFileID) -> Action {
    switch text {
    case .lastValid: .restore(file)
    case .starter: .replaceWithStarter(file)
    }
  }
}
