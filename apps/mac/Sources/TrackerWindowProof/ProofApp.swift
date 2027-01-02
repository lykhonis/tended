import Foundation
import TrackerCollect

enum ProofApp: String, CaseIterable, Codable {
  case textEdit = "textedit"
  case vsCode = "vscode"
  case chrome

  var name: String {
    switch self {
    case .textEdit: "TextEdit"
    case .vsCode: "VS Code"
    case .chrome: "Google Chrome"
    }
  }

  var bundleIdentifier: String {
    switch self {
    case .textEdit: "com.apple.TextEdit"
    case .vsCode: "com.microsoft.VSCode"
    case .chrome: ChromeTabReader.bundleIdentifier
    }
  }
}

struct AppLaunch {
  let app: ProofApp
  let arguments: [String]
  let documents: [String]
  let environment: [String: String]
  let windows: InventedWindows
  var profile: String?
}

enum StartFailure: Error {
  case notInstalled
  case reported(String)
  case ranBefore
  case ended
  case partEnded
  case notNamedByItsLock
  case endedBeforeItWasRead
  case automation(AutomationAnswer)

  var outcome: RowOutcome {
    switch self {
    case .notInstalled, .reported, .ranBefore, .ended, .partEnded: .failed
    case .notNamedByItsLock, .endedBeforeItWasRead, .automation: .skipped
    }
  }

  var words: String {
    switch self {
    case .notInstalled: "It is not installed"
    case .reported(let code):
      "macOS reported an error at its start (\(code)). It may still be open; close it yourself"
    case .ranBefore:
      "macOS gave a process that ran before the proof asked for it, so it was left alone. "
        + "Windows named as the proof's may be open in it; close them"
    case .ended: "It ended at once"
    case .partEnded: "It was not started, because the part had ended"
    case .notNamedByItsLock:
      "A Chrome of the proof was started and not read, because the lock of its profile did not name it. "
        + "It was asked to quit"
    case .endedBeforeItWasRead: "A Chrome of the proof was started and not read, because it had ended"
    case .automation(.refused): "Not allowed to control Google Chrome under Automation"
    case .automation(.unclear(let code)): "macOS did not say whether Automation is allowed (\(code))"
    case .automation: "Automation was not allowed \(PermissionWait.words)"
    }
  }
}

struct StartedApp: Codable, Equatable {
  let app: ProofApp
  let processID: Int32
  let startTime: Int64
  let folder: String
}

struct Leftover {
  let app: ProofApp
  let folder: String
  let isInUse: Bool

  var folderName: String { URL(filePath: folder).lastPathComponent }
}

protocol AppControl: Sendable {
  func isInstalled(_ app: ProofApp) -> Bool
  func start(_ launch: AppLaunch) async -> Result<Int32, StartFailure>
  func bringToFront(_ processID: Int32) -> Bool
  func raiseOtherWindow(_ processID: Int32) -> Bool
  func bundleIdentifier(of processID: Int32) -> String?
  func askToQuit(_ processID: Int32)
}
