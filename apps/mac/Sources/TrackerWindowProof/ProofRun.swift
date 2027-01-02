import Foundation
import TrackerCore

struct ProofSystem: Sendable {
  let isTrusted: @Sendable (_ prompt: Bool) -> Bool
  let signature: @Sendable () -> CodeSignature
  let probe: @Sendable (_ namesLibrary: Bool) -> ProbeAnswer
  let systemIntegrity: @Sendable () -> String
  let now: @Sendable () -> Int64
  let pause: @Sendable (Duration) async throws -> Void
  let processorSeconds: @Sendable () -> Double
  let processes: ProcessTable
  let guardian: ReadingGuard
  let windows: any WindowSystem
  let apps: any AppControl
  let invented: String
}

struct ProofRun {
  let arguments: ProofArguments
  let system: ProofSystem

  func run() async throws {
    let folder = ProofFolder(path: arguments.output)
    try PrivateFile.makeFolder(arguments.output)
    let startedApps = StartedApps(list: folder, processes: system.processes, invented: system.invented)
    let stillOpen = arguments.isDry ? nil : appsStillOpen(startedApps)
    var results: [RowResult] = []
    for row in ProofRow.allCases { results.append(await result(of: row, in: folder, startedApps)) }
    let table = ResultsTable(
      bundle: arguments.bundle, signature: system.signature(), stillOpen: stillOpen, results: results)
    try PrivateFile.write(Data(table.text.utf8), to: arguments.results)
  }

  private func appsStillOpen(_ startedApps: StartedApps) -> String? {
    do {
      let names = try startedApps.removeUnusedFolders().map(\.app.name)
      return names.isEmpty ? nil : names.joined(separator: ", ")
    } catch {
      return "not known, because the clean-up stopped (\(error.domainAndCode))"
    }
  }

  private func result(of row: ProofRow, in folder: ProofFolder, _ startedApps: StartedApps) async -> RowResult {
    if arguments.isDry { return RowResult(row: row, outcome: .skipped, seen: "Dry run") }
    guard arguments.rows.contains(row) else { return RowResult(row: row, outcome: .skipped, seen: "Not chosen") }
    if Task.isCancelled { return stopped(row, CancellationError()) }
    do {
      switch row {
      case .permissionSurvives:
        return try await TrustRow(bundle: arguments.bundle, folder: folder, system: system).run()
      case .libraryInjection:
        return LibraryRow(bundle: arguments.bundle, system: system).run()
      case .frontWindow:
        return try await windowRow(row, in: folder, startedApps) { try await FrontWindowRow(parts: $0).run() }
      case .editor: return try await windowRow(row, in: folder, startedApps) { try await EditorRow(parts: $0).run() }
      case .terminal: return RowResult(row: row, parts: TerminalRow.parts)
      case .cost:
        return try await windowRow(row, in: folder, startedApps) {
          try await CostRow(parts: $0, minutes: arguments.minutes).run()
        }
      case .tabByAccessibility, .tabByAppleEvents, .privateWindow, .changeInBrowser, .webApp, .monitor:
        return RowResult(row: row, outcome: .skipped, seen: "Not built yet")
      }
    } catch {
      return stopped(row, error)
    }
  }

  private func stopped(_ row: ProofRow, _ error: any Error) -> RowResult {
    let reason = Task.isCancelled ? "The run was stopped" : "The row stopped (\(error.domainAndCode))"
    return RowResult(row: row, outcome: .failed, seen: reason)
  }

  private func windowRow(
    _ row: ProofRow, in folder: ProofFolder, _ startedApps: StartedApps,
    _ run: (RowParts) async throws -> [PartResult]
  ) async throws -> RowResult {
    guard arguments.bundle.certificate != nil else {
      return RowResult(row: row, outcome: .skipped, seen: "Signed ad hoc, a run is a comparison and reads no window")
    }
    guard system.isTrusted(false) else {
      return RowResult(row: row, outcome: .skipped, seen: "Not allowed under Accessibility")
    }
    _ = try startedApps.removeUnusedFolders()
    let files = ProofFiles(path: try PrivateFile.makeNewFolder(below: system.invented))
    let watch = FrontWatch(windows: system.windows, guardian: system.guardian, now: system.now, read: Sight.read)
    let stage = Stage(files: files, folder: folder, system: system, watch: watch, startedApps: startedApps)
    let changes = system.windows.changes()
    let following = Task { await watch.follow(changes) }
    let result: RowResult
    do {
      try files.make()
      result = RowResult(row: row, parts: try await run(RowParts(row: row, stage: stage)))
    } catch {
      result = stopped(row, error)
    }
    // In a task of its own, because a run that a signal stopped is cancelled and would not wait for its apps.
    let haveAllQuit = await Task { try await stage.quitAll() }.result
    following.cancel()
    await following.value
    var problems: [String] = []
    do {
      if try !haveAllQuit.get() { problems.append(RowParts.leftOpen) }
      _ = try startedApps.removeUnusedFolders(and: files.path)
    } catch {
      problems.append("The clean-up stopped (\(error.domainAndCode))")
    }
    guard !problems.isEmpty else { return result }
    return RowResult(row: row, outcome: .failed, seen: ([result.seen] + problems).joined(separator: ". "))
  }
}
