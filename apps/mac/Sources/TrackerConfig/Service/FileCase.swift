import Foundation
import TrackerCore

/// What the file holds, compared with the store. Every look and every action decides by this one place. A write of the
/// app is open when the app has stored a change of its own that the file does not have yet.
enum FileCase: Sendable, Equatable {
  /// The text in force.
  case agrees
  /// The text it held when it last agreed with the store, while a write is open: nobody has edited it.
  case behind
  case missing
  /// Another text without an open write, and it can be accepted.
  case edited(ConfigDocument)
  /// Another text without an open write, and it cannot be accepted.
  case refused([ConfigIssue])
  /// Another text while a write is open.
  case conflict(ConfigConflict)
}

/// The file and the store at one moment, and what follows from the two.
struct FileSituation: Sendable {
  let file: ConfigFileContent
  let history: ConfigHistory
  let inForce: ConfigText
  let keptHash: String?
  let captureReviewedThrough: Int
  /// nil when there is no file.
  let fileID: ConfigFileID?
  let fileCase: FileCase
  var fileSHA256: String? { if case .text(let sha256) = fileID { sha256 } else { nil } }
  var isFileLinked: Bool { if case .text(_, true) = file { true } else { false } }

  init(
    file: ConfigFileContent, history: ConfigHistory, inForce: ConfigText, keptHash: String?,
    captureReviewedThrough: Int
  ) {
    self.file = file
    self.history = history
    self.inForce = inForce
    self.keptHash = keptHash
    self.captureReviewedThrough = captureReviewedThrough
    let isAnyStored = history != ConfigHistory(versions: [])
    let isWriteOpen = isAnyStored && keptHash != inForce.sha256
    switch file {
    case .missing:
      fileID = nil
      fileCase = .missing
    case .unreadable(let reason, let identity):
      let id = ConfigFileID.unreadable(reason, identity)
      fileID = id
      let issues = [reason.issue]
      fileCase =
        isWriteOpen
        ? .conflict(ConfigConflict(file: id, changes: [], issues: issues)) : .refused(issues)
    case .text(let data, _):
      let text = ConfigText(data)
      fileID = .text(sha256: text.sha256)
      if text.sha256 == inForce.sha256 {
        fileCase = .agrees
      } else if !isWriteOpen {
        fileCase =
          switch text.read(current: history.current) {
          case .document(let document): .edited(document)
          case .issues(let issues): .refused(issues)
          }
      } else if text.sha256 == keptHash {
        fileCase = .behind
      } else {
        fileCase = .conflict(ConfigConflict(text, current: history.current))
      }
    }
  }
}

extension ConfigConflict {
  fileprivate init(_ text: ConfigText, current: ConfigDocument) {
    let issues: [ConfigIssue] =
      switch text.read(current: current) {
      case .document: []
      case .issues(let issues): issues
      }
    // A file that lacks an identifier in force cannot be accepted, but it has changes to show.
    let changes: [ConfigChange] =
      switch text.read(current: Config.empty) {
      case .document(let document): Config.changes(from: current, to: document)
      case .issues: []
      }
    self.init(file: .text(sha256: text.sha256), changes: changes, issues: issues)
  }
}

extension UnreadableFile {
  fileprivate var issue: ConfigIssue {
    let (code, detail): (ConfigIssueCode, String) =
      switch self {
      case .brokenLink: (.syntax, "The file is a symbolic link that leads to nothing.")
      case .refusedLink: (.syntax, "The file is a symbolic link to the data of the app or to a device.")
      case .notAFile: (.syntax, "There is something in the place of the file that is no file.")
      case .tooLarge: (.tooLarge, "The file is far too large.")
      case .folder: (.syntax, "The configuration folder is a symbolic link, no folder, or of another user.")
      case .system(let error): (.syntax, "The file cannot be read: \(error).")
      }
    return ConfigIssue(code: code, path: "", mark: nil, detail: detail)
  }
}
