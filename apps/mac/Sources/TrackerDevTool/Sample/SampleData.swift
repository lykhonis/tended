import Foundation
import TrackerCore
import TrackerStore

/// The command that fills the app's folders in the separate opencode with invented days and then starts another
/// command, such as the app.
enum SampleData {
  static let usage = "[--without-clients] --then <command…>"
  private static let withoutClientsOption = "--without-clients"

  /// Gives the exit status of a command that was run in an environment.
  typealias Launch = (_ command: [String], _ environment: [String: String]) throws -> Int32

  private static let refusal = CommandResult(
    exitCode: 2,
    errorOutput: "Invented days are stored only in the separate opencode: TRACKER_SANDBOX must name its folder, "
      + "and the folders of the app must be inside it.\n")

  static func run(
    _ arguments: [String], environment: [String: String], now: Int64, timeZone: String, launch: Launch
  ) -> CommandResult {
    let withoutClients = arguments.first == withoutClientsOption
    let options = withoutClients ? Array(arguments.dropFirst()) : arguments
    let command = Array(options.dropFirst())
    guard options.first == "--then", !command.isEmpty else { return .wrongUsage(of: [.sampleData]) }
    guard let paths = paths(in: environment) else { return refusal }
    do {
      let sample = SampleDays(now: now, timeZone: timeZone, withoutClients: withoutClients)
      try store(sample, in: paths, now: now, timeZone: timeZone)
    } catch {
      return CommandResult(exitCode: EXIT_FAILURE, errorOutput: "The sample could not be stored: \(error)\n")
    }
    do {
      return CommandResult(exitCode: try launch(command, environment))
    } catch {
      return CommandResult(exitCode: 127, errorOutput: "\(command[0]) could not be started: \(error)\n")
    }
  }

  /// nil unless all that is written ends up in the folder of the separate opencode.
  private static func paths(in environment: [String: String]) -> AppPaths? {
    // In the separate opencode neither the name nor the home folder decides a path that is used here.
    guard let sandbox = try? AppPaths.sandbox(in: environment),
      let paths = try? AppPaths(bundleName: "Sample", homeDirectory: sandbox, environment: environment),
      [paths.database, paths.configuration].allSatisfy({ StoragePlace.isInside(sandbox, path: $0) })
    else { return nil }
    return paths
  }

  private static func store(_ sample: SampleDays, in paths: AppPaths, now: Int64, timeZone: String) throws {
    for folder in [paths.applicationSupport, paths.configuration] {
      try FileManager.default.createDirectory(
        atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    let database = try TrackerDatabase(path: paths.database)
    try store(sample.appRuns, in: database, now: now)
    _ = try ObservationStore(database: database).insert(sample.observations, receivedAt: now)
    let corrections = CorrectionStore(database: database)
    let known = Set(try corrections.corrections().map(\.id))
    for correction in sample.corrections where !known.contains(correction.id) { try corrections.add(correction) }

    guard sample.hasClients else { return }
    let configuration = try SampleConfiguration.read()
    let versions = ConfigStore(database: database)
    if try versions.configHistory().inForce == nil {
      let days = SampleDays.days(endingAt: now, timeZone: timeZone)
      _ = try versions.appendConfigVersion(
        source: configuration.source, document: configuration.document, origin: .app, acceptedAt: now,
        acceptedDay: days[days.count - 1], applyFrom: days[0], fileSHA256: nil)
      try Data(configuration.source.utf8).write(
        to: URL(filePath: "\(paths.configuration)/config.yaml"), options: .atomic)
    }
  }

  /// The store names a running time only to the one that starts it. One that was stored in part cannot be written to
  /// again, so the whole one is stored beside it and covers it.
  private static func store(_ appRuns: [AppRun], in database: TrackerDatabase, now: Int64) throws {
    let range = TimeRange(start: appRuns.map(\.startedAt).min() ?? now, end: now)
    let stored = try CalculationLoader(database: database)
      .calculationInput(range: range, now: now, config: ConfigHistory(versions: [])).appRuns
    let runs = RunStore(database: database)
    for run in appRuns where !stored.contains(run) {
      let id = try runs.startRun(at: run.startedAt)
      try runs.runAlive(id: id, at: run.lastAliveAt)
      if let stoppedAt = run.stoppedAt { try runs.stopRun(id: id, at: stoppedAt) }
    }
  }
}
