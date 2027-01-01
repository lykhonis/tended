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
  let tabReader: @Sendable (_ route: TabRoute, _ onLate: @escaping @Sendable () -> Void) -> any TabReading
  let chrome: any ChromeDriving
  let pages: any PageServing
  let invented: String
}

struct ProofRun {
  let arguments: ProofArguments
  let system: ProofSystem

  func run() async throws {
    let folder = ProofFolder(path: arguments.output)
    try PrivateFile.makeFolder(arguments.output)
    let startedApps = StartedApps(list: folder, processes: system.processes, invented: system.invented)
    let leftovers = arguments.isDry ? [] : leftFromEarlierRuns(startedApps)
    var results: [RowResult] = []
    for row in ProofRow.allCases { results.append(await result(of: row, after: results, in: folder, startedApps)) }
    system.pages.stop()
    let table = ResultsTable(
      bundle: arguments.bundle, signature: system.signature(), leftovers: leftovers, results: results)
    try PrivateFile.write(Data(table.text.utf8), to: arguments.results)
  }

  private func leftFromEarlierRuns(_ startedApps: StartedApps) -> [String] {
    do {
      try startedApps.removeUnusedFolders()
      let leftovers = try startedApps.leftovers()
      let open = leftovers.filter(\.isInUse).map { "\($0.app.name) (folder \($0.folderName))" }
      let notRemoved = Set(leftovers.filter { !$0.isInUse }.map { "folder \($0.folderName)" }).sorted()
      return [("Still open from an earlier run", open), ("Not removed after an earlier run", notRemoved)]
        .filter { !$0.1.isEmpty }.map { "\($0.0): \($0.1.joined(separator: ", "))" }
    } catch {
      return ["Still open from an earlier run: not known, because the clean-up stopped (\(error.reason))"]
    }
  }

  private func result(
    of row: ProofRow, after earlier: [RowResult], in folder: ProofFolder, _ startedApps: StartedApps
  ) async -> RowResult {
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
      case .tabByAccessibility:
        return try await tabRow(row, [.accessibility], in: folder, startedApps) {
          try await TabRow(parts: $0, route: $1).run()
        }
      case .tabByAppleEvents:
        return try await tabRow(row, [.appleEvents], in: folder, startedApps) {
          try await TabRow(parts: $0, route: $1).run()
        }
      case .privateWindow:
        let repeats = Repeats()
        return try await tabRow(row, Self.routes(after: earlier), in: folder, startedApps) {
          try await PrivacyRow(parts: $0, route: $1, repeats: repeats).run()
        }
      case .changeInBrowser:
        return try await tabRow(row, Self.routes(after: earlier), in: folder, startedApps) {
          try await BrowserChangeRow(parts: $0, route: $1).run()
        }
      case .webApp, .monitor:
        return RowResult(row: row, outcome: .skipped, seen: "Not built yet")
      }
    } catch {
      return stopped(row, error)
    }
  }

  private func stopped(_ row: ProofRow, _ error: any Error) -> RowResult {
    let reason = Task.isCancelled ? "The run was stopped" : "The row stopped (\(error.reason))"
    return RowResult(row: row, outcome: .failed, seen: reason)
  }

  private static func routes(after earlier: [RowResult]) -> [TabRoute] {
    TabRoute.allCases.filter { route in !earlier.contains { $0.row == route.ownRow && $0.outcome == .failed } }
  }

  private func tabRow(
    _ row: ProofRow, _ routes: [TabRoute], in folder: ProofFolder, _ startedApps: StartedApps,
    _ run: (RowParts, TabRoute) async throws -> [PartResult]
  ) async throws -> RowResult {
    if let reason = whyNoWindowIsRead(in: row) { return reason }
    if routes.isEmpty {
      return RowResult(row: row, outcome: .skipped, seen: "No reader is left, because the row of each failed")
    }
    if case .failed(let words) = await system.pages.start() {
      return RowResult(row: row, outcome: .failed, seen: words)
    }
    var results: [RowResult] = []
    for route in routes {
      results.append(
        try await windowRow(row, reading: route, in: folder, startedApps) { try await run($0, route) })
    }
    return RowResult(row: row, results: results)
  }

  private func whyNoWindowIsRead(in row: ProofRow) -> RowResult? {
    guard arguments.bundle.certificate != nil else {
      return RowResult(row: row, outcome: .skipped, seen: "Signed ad hoc, a run is a comparison and reads no window")
    }
    guard system.isTrusted(false) else {
      return RowResult(row: row, outcome: .skipped, seen: "Not allowed under Accessibility")
    }
    return nil
  }

  private func windowRow(
    _ row: ProofRow, reading route: TabRoute? = nil, in folder: ProofFolder, _ startedApps: StartedApps,
    _ run: (RowParts) async throws -> [PartResult]
  ) async throws -> RowResult {
    if let reason = whyNoWindowIsRead(in: row) { return reason }
    let late = LateMark()
    let tabs = route.map { [system.tabReader($0, late.set)] } ?? []
    if Task.isCancelled { return stopped(row, CancellationError()) }
    try startedApps.removeUnusedFolders()
    let files = ProofFiles(path: try PrivateFile.makeNewFolder(below: system.invented))
    let watch = FrontWatch(
      windows: system.windows, tabs: tabs, late: late, guardian: system.guardian, now: system.now, read: Sight.read)
    let stage = Stage(files: files, folder: folder, system: system, watch: watch, startedApps: startedApps)
    await watch.startFollowing()
    let result: RowResult
    do {
      try files.make()
      result = RowResult(row: row, parts: try await run(RowParts(row: row, stage: stage)))
    } catch {
      result = stopped(row, error)
    }
    // In a task of its own, because a run that a signal stopped is cancelled and would not wait for its apps.
    let quitting = await Task { try await stage.quitAll() }.result
    await watch.stopFollowing()
    var problems: [String] = []
    do {
      let left = try quitting.get()
      if !left.isEmpty { problems.append(RowParts.leftOpen(left)) }
      try startedApps.removeUnusedFolders(and: files.path)
      if let leftover = try startedApps.leftovers().first(where: { $0.folder == files.path }) {
        let fate = leftover.isInUse ? "stays while \(leftover.app.name) uses it" : "could not be removed"
        problems.append("The folder \(leftover.folderName) \(fate)")
      }
    } catch {
      problems.append("The clean-up stopped (\(error.reason))")
    }
    guard !problems.isEmpty else { return result }
    return RowResult(row: row, outcome: .failed, seen: ([result.seen] + problems).joined(separator: ". "))
  }
}
