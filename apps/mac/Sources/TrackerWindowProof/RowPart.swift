struct Finding {
  let outcome: RowOutcome
  let seen: String
  var alwaysSaid: String?

  static func passed(_ seen: String) -> Finding { Finding(outcome: .passed, seen: seen) }
  static func failed(_ seen: String) -> Finding { Finding(outcome: .failed, seen: seen) }
}

struct PartResult {
  let name: String
  let outcome: RowOutcome
  let seen: String
}

extension RowResult {
  init(row: ProofRow, results: [RowResult]) {
    self.init(
      row: row, outcome: Self.outcome(of: results.map(\.outcome), for: row),
      seen: results.map(\.seen).joined(separator: ". "))
  }

  private static func outcome(of outcomes: [RowOutcome], for row: ProofRow) -> RowOutcome {
    if outcomes.contains(.failed) { return .failed }
    return outcomes.contains(.passed) && !row.needsTheOwnersLook ? .passed : .skipped
  }

  init(row: ProofRow, parts: [PartResult]) {
    let outcome = Self.outcome(of: parts.map(\.outcome), for: row)
    let seen = parts.map { "\($0.name) (\($0.outcome.rawValue)): \($0.seen)" }.joined(separator: ". ")
    self.init(row: row, outcome: outcome, seen: seen)
  }
}

struct RowParts {
  static func leftOpen(_ apps: [StartedApp]) -> String {
    ProofApp.allCases.filter(apps.map(\.app).contains).map { "\($0.name) was asked to quit and was left open" }
      .joined(separator: ". ")
  }

  let row: ProofRow
  let stage: Stage

  func part(_ app: ProofApp, _ body: () async throws -> Finding) async throws -> PartResult {
    try await part(app.name, recording: app.rawValue, needing: app, body)
  }

  func part(
    _ route: TabRoute, _ body: (ChromeSession) async throws -> Finding
  ) async throws -> PartResult {
    let result = try await part(route.reader, recording: route.recording, needing: .chrome) {
      try await ChromeSession.run(on: stage, reading: route, body)
    }
    guard let limits = route.limits else { return result }
    return PartResult(name: result.name, outcome: result.outcome, seen: "\(result.seen). \(limits)")
  }

  func part(
    _ name: String, recording: String, needing app: ProofApp, _ body: () async throws -> Finding
  ) async throws -> PartResult {
    guard stage.isInstalled(app) else {
      return PartResult(name: name, outcome: .skipped, seen: "\(app.name) is not installed")
    }
    await stage.watch.beginPart()
    let finding = try await body()
    let left = try await stage.quitAll()
    let sights = await stage.watch.sightsOfPart
    try stage.folder.record(sights.map(\.reading), row: row, name: recording)
    let judged = Self.judge(sights) ?? finding
    let seen = [judged.seen, finding.alwaysSaid, left.isEmpty ? nil : Self.leftOpen(left)]
    return PartResult(
      name: name, outcome: left.isEmpty ? judged.outcome : .failed,
      seen: seen.compactMap(\.self).joined(separator: ". "))
  }

  private static func judge(_ sights: [Sight]) -> Finding? {
    if sights.contains(where: \.reading.showedOther) {
      return .failed("It showed a window that is not the proof's, so the part ended and nothing of it was kept")
    }
    if sights.contains(where: { $0.reading.partEnd == .mixedTab }) {
      return .failed("A tab had the address of one page and the title of another")
    }
    if let leak = sights.lazy.compactMap({ $0.window?.leak }).first { return .failed(leak) }
    return sights.lazy.compactMap(\.problem).first.map { .failed("A row the filter made is not valid: \($0)") }
  }
}
