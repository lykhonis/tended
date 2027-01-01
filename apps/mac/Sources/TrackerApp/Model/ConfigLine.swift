import TrackerConfig

enum ConfigLine: Equatable {
  case startFailed
  case lookProblem(ConfigLookProblem)
  case conflict
  case invalidFile(restores: RestoredText)
  case writeFailed, captureWidened, notice

  enum RestoredText: Equatable { case lastValid, starter }

  static func first(overview: ConfigOverview, startFailed: Bool) -> ConfigLine? {
    if startFailed { return .startFailed }
    if let problem = overview.lookProblem { return .lookProblem(problem) }
    switch overview.state {
    case .conflict: return .conflict
    case .invalid: return .invalidFile(restores: overview.versionInForce == nil ? .starter : .lastValid)
    case .current, .missing: break
    }
    if overview.fileWriteFailed { return .writeFailed }
    if !overview.captureWidenings.isEmpty { return .captureWidened }
    return overview.notice == nil ? nil : .notice
  }

  var needsOwner: Bool {
    switch self {
    case .startFailed, .lookProblem, .conflict, .invalidFile, .writeFailed, .captureWidened: true
    case .notice: false
    }
  }
}
