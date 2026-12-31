enum ProofApp: String, CaseIterable, Codable {
  case textEdit = "textedit"
  case vsCode = "vscode"

  var name: String {
    switch self {
    case .textEdit: "TextEdit"
    case .vsCode: "VS Code"
    }
  }

  var bundleIdentifier: String {
    switch self {
    case .textEdit: "com.apple.TextEdit"
    case .vsCode: "com.microsoft.VSCode"
    }
  }
}

struct AppLaunch {
  let app: ProofApp
  let arguments: [String]
  let documents: [String]
  let environment: [String: String]
  let windows: InventedWindows
}

enum StartFailure: Error {
  case notInstalled
  case reported(String)
  case ranBefore
  case ended
  case partEnded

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
    }
  }
}

struct StartedApp: Codable, Equatable {
  let app: ProofApp
  let processID: Int32
  let startTime: Int64
  let folder: String
}

protocol AppControl: Sendable {
  func isInstalled(_ app: ProofApp) -> Bool
  func start(_ launch: AppLaunch) async -> Result<Int32, StartFailure>
  func bringToFront(_ processID: Int32) -> Bool
  func raiseOtherWindow(_ processID: Int32) -> Bool
  func askToQuit(_ processID: Int32)
}
