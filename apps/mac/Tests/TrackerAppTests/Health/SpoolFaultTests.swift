import Foundation
import Synchronization
import Testing
import TrackerCollect
import TrackerCore

@testable import TrackerApp

/// Each thing that the reader of the spool does fails once. The failure goes with the next pass that works, and the menu bar
/// warns only when something waits to be stored.
@MainActor @Suite struct SpoolFaultTests {
  private nonisolated static let name = "server-101-0a1b2c3d4e5f.1000.jsonl"
  private static let line =
    #"{"v":1,"id":"a","source":"opencode.server","kind":"run.started","at":1000,"sessionID":"ses_sample","data":{}}"#

  private let activity = RecordingActivity()
  private let folder = FileManager.default.temporaryDirectory.appending(path: "tracker-fault-\(UUID().uuidString)")

  @Test(arguments: Fault.allCases)
  func aFaultThatDoesNotLastLeavesNoFailure(fault: Fault) async throws {
    let store = FaultyStore()
    try await read(store, failing: fault, isAlive: fault.isOfALivingWriter) { pass in
      if pass == 1 {
        #expect(activity.failures.count == 1, "\(fault)")
        #expect(activity.isStoring == !fault.keepsSomethingUnstored, "\(fault)")
      }
      if pass == 2 {
        #expect(activity.failures.isEmpty, "\(fault)")
        #expect(activity.isStoring, "\(fault)")
      }
    }
    #expect(store.positions.isEmpty == !fault.isOfALivingWriter)
  }

  @Test func aFailureGoesWithItsFile() async throws {
    try await read(FaultyStore(), failing: .storing, isAlive: true) { pass in
      if pass == 1 {
        #expect(activity.failures.count == 1)
        try FileManager.default.removeItem(at: folder.appending(path: Self.name))
      }
      if pass == 2 { #expect(activity.failures.isEmpty) }
    }
  }

  /// The fault comes in the first pass, or in the second one when the file has to be stored already.
  private func read(
    _ store: FaultyStore, failing fault: Fault, isAlive: Bool, after check: @escaping @Sendable (Int) throws -> Void
  ) async throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try Data((Self.line + "\n").utf8).write(to: folder.appending(path: Self.name))
    let faults = Faults()
    let first = fault == .position ? 1 : 0
    if first == 0 { faults.arm(fault) }
    let passes = Passes(count: 2 + first) { pass in
      if pass == first { faults.arm(fault) }
      if pass > first { try check(pass - first) }
    }
    store.faults.withLock { $0 = faults }
    let files = FaultyFiles(
      files: SystemSpoolFiles(
        folder: folder.path(percentEncoded: false), asideFolder: "\(folder.path(percentEncoded: false)).aside"),
      faults: faults)
    try await reader(files, store, passes, isAlive: isAlive).run()
    if let error = passes.error { throw error }
  }

  /// The next pass comes also when nothing in the folder changes any more.
  @Test(arguments: Fault.allCases) func aFaultIsRetriedWithoutAChange(fault: Fault) async throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try Data((Self.line + "\n").utf8).write(to: folder.appending(path: Self.name))
    let faults = Faults()
    faults.arm(fault)
    let store = FaultyStore()
    store.faults.withLock { $0 = faults }
    let files = FaultyFiles(
      files: SystemSpoolFiles(
        folder: folder.path(percentEncoded: false), asideFolder: "\(folder.path(percentEncoded: false)).aside"),
      faults: faults)
    let (retries, retry) = AsyncStream.makeStream(of: Void.self)
    let reader = reader(files, store, NoChanges(), isAlive: false) { for await _ in retries { return } }
    let reading = Task { try await reader.run() }
    await until { !activity.failures.isEmpty }
    #expect(activity.failures.count == 1)
    let listings = files.listings.value
    retry.yield()
    await until { activity.failures.isEmpty }
    #expect(activity.failures.isEmpty && store.positions.isEmpty)
    #expect(files.listings.value == listings + 1)

    // Without a failure there is nothing to repeat.
    retry.yield()
    try await Task.sleep(for: .milliseconds(50))
    #expect(files.listings.value == listings + 1)
    reading.cancel()
    try await reading.value
  }

  @Test func theStateOfTheSpoolHasAFailureOfItsOwn() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try Data((Self.line + "\n").utf8).write(to: folder.appending(path: Self.name))
    let faults = Faults()
    let files = FaultyFiles(
      files: SystemSpoolFiles(
        folder: folder.path(percentEncoded: false), asideFolder: "\(folder.path(percentEncoded: false)).aside"),
      faults: faults)
    let reader = reader(files, FaultyStore(), NoChanges(), isAlive: true)
    for fault in [Fault.listing, .reading] {
      faults.arm(fault)
      _ = reader.status()
      #expect(activity.failures.map(\.technical) == ["\(fault) failed"])
      #expect(activity.isStoring)
      #expect(reader.status().liveServerWriters == 1)
      #expect(activity.failures.isEmpty)
    }
  }

  private func reader(
    _ files: any SpoolFiles, _ store: any ObservationStoring, _ watcher: any FolderWatching, isAlive: Bool,
    untilRetry: @escaping @Sendable () async throws -> Void = { try await Task.sleep(for: .seconds(600)) }
  ) -> SpoolReader {
    SpoolReader(
      files: files, store: store, watcher: watcher, processExists: { _ in isAlive }, now: { 5000 },
      untilRetry: untilRetry, onStored: activity.stored, report: activity.report)
  }
}

private struct NoChanges: FolderWatching {
  func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

enum Fault: CaseIterable {
  case listing, positions, position, reading, storing, deleting, forgetting

  /// The others happen when the file of a writer that has ended is finished.
  var isOfALivingWriter: Bool { self == .position }
  /// Known only as that of the file itself: a position that cannot be read can hide lines.
  var keepsSomethingUnstored: Bool { [.listing, .position, .reading, .storing].contains(self) }
}

/// Lets one call fail once.
final class Faults: Sendable {
  private let armed = Mutex<Fault?>(nil)

  func arm(_ fault: Fault) { armed.withLock { $0 = fault } }

  func check(_ fault: Fault) throws {
    let fails = armed.withLock { armed in
      guard armed == fault else { return false }
      armed = nil
      return true
    }
    if fails { throw SampleError("\(fault) failed") }
  }
}

/// Lets the reader pass again, and looks before it does.
private final class Passes: FolderWatching {
  private struct State {
    var pass = 0
    var error: (any Error)?
  }

  private let count: Int
  private let look: @Sendable (Int) throws -> Void
  private let state = Mutex(State())

  var error: (any Error)? { state.withLock { $0.error } }

  init(count: Int, look: @escaping @Sendable (Int) throws -> Void) {
    self.count = count
    self.look = look
  }

  func changes() -> AsyncStream<Void> {
    AsyncStream(unfolding: { [self] in
      let pass = state.withLock {
        $0.pass += 1
        return $0.pass
      }
      do { try look(pass) } catch { state.withLock { $0.error = error } }
      return pass < count ? () : nil
    })
  }
}

struct FaultyFiles: SpoolFiles {
  let files: any SpoolFiles
  let faults: Faults
  let listings = SharedValue(0)

  var folder: String { files.folder }
  func folderState() -> SpoolFolderState { files.folderState() }
  func list() throws -> [SpoolFile] {
    listings.update { $0 += 1 }
    try faults.check(.listing)
    return try files.list()
  }
  func listAside() throws -> [SpoolFile] { try files.listAside() }
  func read(_ file: SpoolFile, from offset: Int64, count: Int) throws -> Data? {
    try faults.check(.reading)
    return try files.read(file, from: offset, count: count)
  }
  func delete(_ file: SpoolFile, ifSizeIs size: Int64) throws -> Bool {
    try faults.check(.deleting)
    return try files.delete(file, ifSizeIs: size)
  }
  func putAside(_ file: SpoolFile, ifSizeIs size: Int64) throws -> Bool { try files.putAside(file, ifSizeIs: size) }
}

private final class FaultyStore: ObservationStoring {
  let faults = Mutex<Faults?>(nil)
  private let stored = Mutex<[String: Int64]>([:])

  var positions: [String: Int64] { stored.withLock { $0 } }

  private func check(_ fault: Fault) throws { try faults.withLock { $0 }?.check(fault) }

  func store(_ batch: SpoolBatch) throws -> Int {
    try check(.storing)
    stored.withLock { $0[batch.file] = batch.position }
    return batch.observations.count
  }
  func spoolPosition(file: String) throws -> Int64? {
    try check(.position)
    return positions[file]
  }
  func spoolFiles() throws -> Set<String> {
    try check(.positions)
    return Set(positions.keys)
  }
  func forgetSpoolFile(_ file: String) throws {
    try check(.forgetting)
    _ = stored.withLock { $0.removeValue(forKey: file) }
  }
  func insert(_ observations: [Observation], receivedAt: Int64) throws -> Int { 0 }
  func observations(_ query: ObservationQuery) throws -> [Observation] { [] }
  func ingestHealth() throws -> IngestHealth { .sample() }
}
