import TrackerCore
import TrackerStore

/// Everything a calculation can read, as plain values, and the same stored in a database.
struct StoredDay {
  var observations: [Observation] = []
  var appRuns: [AppRun] = []
  var imports: [ImportRecord] = []
  var corrections: [Correction] = []
  var versions: [ConfigVersion] = []
  var now: Int64 = 0

  /// All of it, without the store.
  func everything(_ range: TimeRange, config: ConfigHistory? = nil) -> CalculationInput {
    CalculationInput(
      observations: observations, imports: imports, appRuns: appRuns, corrections: corrections,
      config: config ?? ConfigHistory(versions: versions), range: range, now: now)
  }

  /// Through the functions of the stores. The versions have the numbers from 1.
  func store(in database: TrackerDatabase) throws {
    _ = try ObservationStore(database: database).insert(observations, receivedAt: 1)
    let runs = RunStore(database: database)
    for run in appRuns {
      let id = try runs.startRun(at: run.startedAt)
      try runs.runAlive(id: id, at: run.lastAliveAt)
      if let stoppedAt = run.stoppedAt { try runs.stopRun(id: id, at: stoppedAt) }
    }
    let importStore = ImportStore(database: database)
    for record in imports { try importStore.recordImport(range: record.range, sessionIDs: record.sessionIDs, at: 1) }
    let correctionStore = CorrectionStore(database: database)
    for correction in corrections { try correctionStore.add(correction) }
    let configStore = ConfigStore(database: database)
    for version in versions {
      let number = try configStore.appendConfigVersion(
        source: "version: 1\n", document: version.document, origin: version.origin, acceptedAt: version.acceptedAt,
        acceptedDay: "2026-01-01", applyFrom: version.appliesFrom, fileSHA256: nil)
      if version.undone {
        _ = try configStore.appendConfigUndo(versions: [number], at: 1, unlessBlocked: { _ in [] })
      }
    }
  }

  /// A new database in memory with all of it.
  func loader() throws -> CalculationLoader {
    let database = try TrackerDatabase(path: ":memory:")
    try store(in: database)
    return CalculationLoader(database: database)
  }
}
