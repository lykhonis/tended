struct Finding {
  let outcome: RowOutcome
  let seen: String

  static func passed(_ seen: String) -> Finding { Finding(outcome: .passed, seen: seen) }
  static func failed(_ seen: String) -> Finding { Finding(outcome: .failed, seen: seen) }
}

struct PartResult {
  let name: String
  let outcome: RowOutcome
  let seen: String
}

extension RowResult {
  init(row: ProofRow, parts: [PartResult]) {
    let outcomes = parts.map(\.outcome)
    let outcome: RowOutcome =
      outcomes.contains(.failed) ? .failed : outcomes.contains(.passed) ? .passed : .skipped
    let seen = parts.map { "\($0.name) (\($0.outcome.rawValue)): \($0.seen)" }.joined(separator: ". ")
    self.init(row: row, outcome: outcome, seen: seen)
  }
}

struct RowParts {
  static let leftOpen = "An app of the proof was asked to quit and was left open"

  let row: ProofRow
  let stage: Stage

  func part(_ app: ProofApp, _ body: () async throws -> Finding) async throws -> PartResult {
    try await part(app.name, recording: app.rawValue, needing: app, body)
  }

  func part(
    _ name: String, recording: String, needing app: ProofApp, _ body: () async throws -> Finding
  ) async throws -> PartResult {
    guard stage.isInstalled(app) else {
      return PartResult(name: name, outcome: .skipped, seen: "\(app.name) is not installed")
    }
    await stage.watch.beginPart()
    let finding = try await body()
    let haveAllQuit = try await stage.quitAll()
    let sights = await stage.watch.sightsOfPart
    try stage.folder.record(sights.map(\.reading), row: row, name: recording)
    let judged = Self.judge(sights) ?? finding
    if haveAllQuit { return PartResult(name: name, outcome: judged.outcome, seen: judged.seen) }
    return PartResult(name: name, outcome: .failed, seen: "\(judged.seen). \(Self.leftOpen)")
  }

  private static func judge(_ sights: [Sight]) -> Finding? {
    if sights.contains(where: \.reading.showedOther) {
      return .failed("It showed a window that is not the proof's, so the part ended and nothing of it was kept")
    }
    return sights.lazy.compactMap(\.problem).first.map { .failed("A row the filter made is not valid: \($0)") }
  }
}
