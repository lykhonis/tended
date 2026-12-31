import Foundation

struct ProofSystem: Sendable {
  let isTrusted: @Sendable (_ prompt: Bool) -> Bool
  let pauseOneSecond: @Sendable () async throws -> Void
  let signature: @Sendable () -> CodeSignature
  let probe: @Sendable (_ namesLibrary: Bool) -> ProbeAnswer
  let systemIntegrity: @Sendable () -> String
}

struct ProofRun {
  let arguments: ProofArguments
  let system: ProofSystem

  func run() async throws {
    let folder = ProofFolder(path: arguments.output)
    var results: [RowResult] = []
    for row in ProofRow.allCases { results.append(await result(of: row, in: folder)) }
    let table = ResultsTable(bundle: arguments.bundle, signature: system.signature(), results: results)
    try PrivateFile.write(Data(table.text.utf8), to: arguments.results)
  }

  private func result(of row: ProofRow, in folder: ProofFolder) async -> RowResult {
    if arguments.isDry { return RowResult(row: row, outcome: .skipped, seen: "Dry run") }
    guard arguments.rows.contains(row) else { return RowResult(row: row, outcome: .skipped, seen: "Not chosen") }
    do {
      switch row {
      case .permissionSurvives:
        return try await TrustRow(bundle: arguments.bundle, folder: folder, system: system).run()
      case .libraryInjection:
        return LibraryRow(bundle: arguments.bundle, system: system).run()
      case .frontWindow, .editor, .terminal, .tabByAccessibility, .tabByAppleEvents, .privateWindow, .cost,
        .changeInBrowser, .webApp, .monitor:
        return RowResult(row: row, outcome: .skipped, seen: "Not built yet")
      }
    } catch {
      return RowResult(row: row, outcome: .failed, seen: "The row stopped (\(error.domainAndCode))")
    }
  }
}
