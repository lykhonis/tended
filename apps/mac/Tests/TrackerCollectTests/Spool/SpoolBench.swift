import Foundation
import Synchronization
import TrackerCollect
import TrackerCore
import TrackerStore

struct Failure: Equatable {
  let file: String
  let error: String
}

/// A spool folder and a database in a temporary folder of their own, removed with this value.
final class SpoolBench: Sendable {
  let spool: String
  /// Where files are put aside. It is not there at first.
  let aside: String
  let store: ObservationStore
  let recorder: StoreRecorder
  private let root: URL
  private let failed = Mutex<[Failure]>([])
  private let reported = Mutex<[SpoolWork: Bool]>([:])

  var failures: [Failure] { failed.withLock { $0 } }
  /// The works whose last report was a failure.
  var failing: Set<SpoolWork> { Set(reported.withLock { $0.filter { !$0.value }.keys }) }
  var files: SystemSpoolFiles { SystemSpoolFiles(folder: spool, asideFolder: aside) }

  init() throws {
    root = FileManager.default.temporaryDirectory.appending(path: "tracker-spool-\(UUID().uuidString)")
    spool = root.appending(path: "spool").path(percentEncoded: false)
    aside = root.appending(path: "aside").path(percentEncoded: false)
    try FileManager.default.createDirectory(atPath: spool, withIntermediateDirectories: true)
    let database = root.appending(path: "tracker.sqlite").path(percentEncoded: false)
    store = ObservationStore(database: try TrackerDatabase(path: database))
    recorder = StoreRecorder(store)
  }

  deinit {
    try? allowWriting(true)
    try? FileManager.default.removeItem(at: root)
  }

  func path(_ name: String) -> String { "\(spool)/\(name)" }

  func write(_ name: String, _ content: Data...) throws {
    try content.reduce(Data(), +).write(to: URL(filePath: path(name)))
  }

  func append(_ name: String, _ content: Data...) throws {
    let handle = try FileHandle(forWritingTo: URL(filePath: path(name)))
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: content.reduce(Data(), +))
  }

  func names() throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: spool).sorted()
  }

  func asideNames() throws -> [String] {
    guard FileManager.default.fileExists(atPath: aside) else { return [] }
    return try FileManager.default.contentsOfDirectory(atPath: aside).sorted()
  }

  func allowWriting(_ allowed: Bool) throws {
    try FileManager.default.setAttributes([.posixPermissions: allowed ? 0o700 : 0o500], ofItemAtPath: spool)
  }

  func ids() throws -> [String] {
    try store.observations(ObservationQuery()).map(\.id)
  }

  /// A new reader, as after a start of the app. `Samples.living` is the only process.
  func reader(
    store: (any ObservationStoring)? = nil, files: (any SpoolFiles)? = nil, watcher: any FolderWatching = Steps([]),
    processExists: @escaping @Sendable (Int32) -> Bool = { $0 == Samples.living },
    untilRetry: @escaping @Sendable () async throws -> Void = { try await Task.sleep(for: .seconds(600)) }
  ) -> SpoolReader {
    SpoolReader(
      files: files ?? self.files, store: store ?? recorder, watcher: watcher, processExists: processExists,
      now: { 5000 }, untilRetry: untilRetry, onStored: {},
      report: { [self] work, outcome in
        switch outcome {
        case .success: reported.withLock { $0[work] = true }
        case .failure(let error):
          reported.withLock { $0[work] = false }
          failed.withLock { $0.append(Failure(file: work.file ?? spool, error: String(describing: error))) }
        }
      })
  }

  /// Starts a new reader, then runs each step and lets that reader read again after it.
  func read(
    store: (any ObservationStoring)? = nil, files: (any SpoolFiles)? = nil,
    processExists: @escaping @Sendable (Int32) -> Bool = { $0 == Samples.living }, then steps: Step...
  ) async throws {
    let watcher = Steps(steps)
    try await reader(store: store, files: files, watcher: watcher, processExists: processExists).run()
    if let error = watcher.error { throw error }
  }
}

typealias Step = @Sendable () throws -> Void

/// Reports one change after each step. It runs a step only when the reader waits for the next change.
final class Steps: FolderWatching {
  private struct State {
    var steps: ArraySlice<Step>
    var error: (any Error)?
  }

  private let state: Mutex<State>

  var error: (any Error)? { state.withLock { $0.error } }

  init(_ steps: [Step]) {
    state = Mutex(State(steps: steps[...]))
  }

  func changes() -> AsyncStream<Void> {
    AsyncStream(unfolding: { [self] in
      guard let step = state.withLock({ $0.steps.popFirst() }) else { return nil }
      do {
        try step()
        return ()
      } catch {
        state.withLock { $0.error = error }
        return nil
      }
    })
  }
}

struct StopError: Error {}

/// The real store, with a record of its batches and a way to fail before or after it did its work.
final class StoreRecorder: ObservationStoring {
  private let store: ObservationStore
  private let beforeStore: @Sendable (SpoolBatch) throws -> Void
  private let afterStore: @Sendable (SpoolBatch) throws -> Void
  private let beforeForget: @Sendable (String) throws -> Void
  private let stored = Mutex<[SpoolBatch]>([])

  var batches: [SpoolBatch] { stored.withLock { $0 } }
  var issues: [IngestIssue] { batches.flatMap(\.issues) }

  init(
    _ store: ObservationStore,
    beforeStore: @escaping @Sendable (SpoolBatch) throws -> Void = { _ in },
    afterStore: @escaping @Sendable (SpoolBatch) throws -> Void = { _ in },
    beforeForget: @escaping @Sendable (String) throws -> Void = { _ in }
  ) {
    self.store = store
    self.beforeStore = beforeStore
    self.afterStore = afterStore
    self.beforeForget = beforeForget
  }

  func store(_ batch: SpoolBatch) throws -> Int {
    try beforeStore(batch)
    let count = try store.store(batch)
    stored.withLock { $0.append(batch) }
    try afterStore(batch)
    return count
  }

  func forgetSpoolFile(_ file: String) throws {
    try beforeForget(file)
    try store.forgetSpoolFile(file)
  }

  func insert(_ observations: [Observation], receivedAt: Int64) throws -> Int {
    try store.insert(observations, receivedAt: receivedAt)
  }

  func observations(_ query: ObservationQuery) throws -> [Observation] { try store.observations(query) }
  func spoolPosition(file: String) throws -> Int64? { try store.spoolPosition(file: file) }
  func spoolFiles() throws -> Set<String> { try store.spoolFiles() }
  func ingestHealth() throws -> IngestHealth { try store.ingestHealth() }
}

/// The real files, with a record of the largest read and a way to act just before a read or a delete.
final class FilesRecorder: SpoolFiles {
  private let files: SystemSpoolFiles
  private let beforeRead: @Sendable (SpoolFile) throws -> Void
  private let beforeDelete: @Sendable (SpoolFile) throws -> Void
  private let beforeAside: @Sendable (SpoolFile) throws -> Void
  private let largest = Mutex(0)

  var folder: String { files.folder }
  var largestRead: Int { largest.withLock { $0 } }

  init(
    _ files: SystemSpoolFiles,
    beforeRead: @escaping @Sendable (SpoolFile) throws -> Void = { _ in },
    beforeDelete: @escaping @Sendable (SpoolFile) throws -> Void = { _ in },
    beforeAside: @escaping @Sendable (SpoolFile) throws -> Void = { _ in }
  ) {
    self.files = files
    self.beforeRead = beforeRead
    self.beforeDelete = beforeDelete
    self.beforeAside = beforeAside
  }

  func folderState() -> SpoolFolderState { files.folderState() }
  func list() throws -> [SpoolFile] { try files.list() }
  func listAside() throws -> [SpoolFile] { try files.listAside() }

  func read(_ file: SpoolFile, from offset: Int64, count: Int) throws -> Data? {
    try beforeRead(file)
    largest.withLock { $0 = max($0, count) }
    return try files.read(file, from: offset, count: count)
  }

  func delete(_ file: SpoolFile, ifSizeIs size: Int64) throws -> Bool {
    try beforeDelete(file)
    return try files.delete(file, ifSizeIs: size)
  }

  func putAside(_ file: SpoolFile, ifSizeIs size: Int64) throws -> Bool {
    try beforeAside(file)
    return try files.putAside(file, ifSizeIs: size)
  }
}
