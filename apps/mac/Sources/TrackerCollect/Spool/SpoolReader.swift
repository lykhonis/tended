import Foundation
import TrackerCore

/// Moves the lines of the spool files into the store and deletes a file when all of it is stored and its writer can
/// add nothing more. A file with a line that only a later version of the app can read is put aside instead, and each start
/// of the app reads it again from its beginning. The store holds the position in every file, so reading can stop anywhere
/// and start again.
public actor SpoolReader {
  /// The most of a file that is held in memory. It is longer than the longest line, so a piece without a newline is a
  /// part of an oversized line.
  public static let pieceBytes = 256 * 1024

  private static let newline = UInt8(ascii: "\n")

  private let files: any SpoolFiles
  private let store: any ObservationStoring
  private let watcher: any FolderWatching
  private let processExists: @Sendable (Int32) -> Bool
  private let now: @Sendable () -> Int64
  private let untilRetry: @Sendable () async throws -> Void
  private let onStored: @Sendable () -> Void
  private let report: @Sendable (SpoolWork, Result<Void, any Error>) -> Void

  /// The files of which this run of the app has read again what an earlier one had read.
  private var readAgain: Set<String> = []
  /// The files with a line for a later version of the app.
  private var hasLaterLine: Set<String> = []

  /// What failed last time, for the retry.
  private var failing: Set<SpoolWork> = []

  // Reading files and writing to the database block, so they get a queue of their own.
  private let queue = DispatchSerialQueue(label: "spool-reader")
  public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

  /// `now` gives milliseconds since 1970 in UTC. `report` gets how each work went each time it is done. After a failure
  /// everything is done again at the next change, or when `untilRetry` returns. `onStored` is called after each batch.
  public init(
    files: any SpoolFiles,
    store: any ObservationStoring,
    watcher: any FolderWatching,
    processExists: @escaping @Sendable (Int32) -> Bool,
    now: @escaping @Sendable () -> Int64,
    untilRetry: @escaping @Sendable () async throws -> Void,
    onStored: @escaping @Sendable () -> Void,
    report: @escaping @Sendable (SpoolWork, Result<Void, any Error>) -> Void
  ) {
    self.files = files
    self.store = store
    self.watcher = watcher
    self.processExists = processExists
    self.now = now
    self.untilRetry = untilRetry
    self.onStored = onStored
    self.report = report
  }

  /// Reads what is there, then reads again after every change, until the task is cancelled. Then it finishes only the
  /// batch it is storing. Throws when the folder cannot be watched.
  public func run() async throws {
    let changes = try watcher.changes()
    readAll()
    // Cancelled when the changes end.
    async let _ = retryFailures()
    for await _ in changes { readAll() }
  }

  private func retryFailures() async {
    while (try? await untilRetry()) != nil, !Task.isCancelled {
      if !failing.isEmpty { readAll() }
    }
  }

  public nonisolated func status() -> SpoolStatus {
    let folder = files.folderState()
    var outcome: Result<Void, any Error> = .success(())
    defer { report(.status, outcome) }
    guard folder != .missing else { return SpoolStatus(folder: folder, liveServerWriters: 0) }
    let found: [SpoolFile]
    do {
      found = try files.list()
    } catch {
      outcome = .failure(error)
      return SpoolStatus(folder: folder, liveServerWriters: 0)
    }
    let latest = latestStarts(found)
    let live = found.filter { file in
      guard file.name.part == .server, !isAbandoned(file, latest) else { return false }
      do {
        return try lastLine(file, end: file.size) == .open
      } catch {
        outcome = .failure(error)
        return true
      }
    }
    return SpoolStatus(folder: folder, liveServerWriters: live.count)
  }

  @discardableResult
  private func attempt<Value>(_ work: SpoolWork, _ action: () throws -> Value) -> Value? {
    do {
      let value = try action()
      succeeded(work)
      return value
    } catch {
      failing.insert(work)
      report(work, .failure(error))
      return nil
    }
  }

  private func succeeded(_ work: SpoolWork) {
    failing.remove(work)
    report(work, .success(()))
  }

  private func readAll() {
    guard let inSpool = attempt(.listing, files.list) else { return }
    // Listed last, so a file that is put aside in between is found twice and not missed.
    let aside = attempt(.listingAside, files.listAside)
    let found = inSpool + (aside ?? [])
    // Without that list, a file put aside would look gone.
    if aside != nil { forgetFiles(except: Set(found.map(\.name.text))) }
    let latest = latestStarts(found)
    for file in found.sorted(by: { $0.name.text < $1.name.text }) where !Task.isCancelled { read(file, latest) }
  }

  /// A file that failed and is gone may have no position, so it is not only the store that knows of such files.
  private func forgetFiles(except found: Set<String>) {
    let known = (attempt(.positions, store.spoolFiles) ?? []).union(failing.compactMap(\.file))
    for file in known.subtracting(found) where !Task.isCancelled {
      succeeded(.reading(file))
      attempt(.cleaning(file)) { try forget(file) }
    }
  }

  private func read(_ file: SpoolFile, _ latest: [String: Int64]) {
    // Asked before reading, so a line the writer added just before it was done is still read.
    let isAbandoned = isAbandoned(file, latest)
    let name = file.name.text
    guard let end = attempt(.reading(name), { try storeLines(file, isAbandoned) }), !Task.isCancelled else { return }
    attempt(.cleaning(name)) {
      guard try isAbandoned || lastLine(file, end: end) == .closed else { return }
      if hasLaterLine.contains(name) {
        _ = try files.putAside(file, ifSizeIs: end)
      } else if try files.delete(file, ifSizeIs: end) {
        try forget(name)
      }
    }
  }

  private func forget(_ file: String) throws {
    try store.forgetSpoolFile(file)
    readAgain.remove(file)
    hasLaterLine.remove(file)
  }

  /// Returns the position up to which the file is stored.
  private func storeLines(_ file: SpoolFile, _ isAbandoned: Bool) throws -> Int64 {
    let start = try store.spoolPosition(file: file.name.text) ?? 0
    if !readAgain.contains(file.name.text) {
      // An observation that is stored already is left out.
      let end = try eachBatch(of: file, from: 0, to: start, isAbandoned) { batch in
        if try store.insert(batch.observations, receivedAt: batch.receivedAt) > 0 { onStored() }
      }
      // It ends earlier when the file is no longer where it was listed.
      if end >= start { readAgain.insert(file.name.text) }
    }
    return try eachBatch(of: file, from: start, to: .max, isAbandoned) { batch in
      _ = try store.store(batch)
      onStored()
    }
  }

  /// Gives the batches that start before `end`, and returns where the last one ended.
  private func eachBatch(
    of file: SpoolFile, from start: Int64, to end: Int64, _ isAbandoned: Bool, take: (SpoolBatch) throws -> Void
  ) throws -> Int64 {
    var position = start
    while !Task.isCancelled, position < end,
      let batch = try autoreleasepool(invoking: { try nextBatch(file, from: position, isAbandoned) })
    {
      if batch.issues.contains(where: \.reason.canBeReadLater) { hasLaterLine.insert(file.name.text) }
      try take(batch)
      position = batch.position
    }
    return position
  }

  // MARK: Whether the writer of a file can add nothing more

  private nonisolated func latestStarts(_ found: [SpoolFile]) -> [String: Int64] {
    Dictionary(found.map { ($0.name.writer, $0.name.startedAt) }, uniquingKeysWith: max)
  }

  /// Whoever has the process number of a file that was put aside is not its writer.
  private nonisolated func isAbandoned(_ file: SpoolFile, _ latest: [String: Int64]) -> Bool {
    file.isAside || latest[file.name.writer, default: 0] > file.name.startedAt || !processExists(file.name.processID)
  }

  private enum LastLine {
    case closed, open
    /// The listed file is no longer there.
    case gone
  }

  private nonisolated func lastLine(_ file: SpoolFile, end: Int64) throws -> LastLine {
    let start = max(0, end - Int64(Self.pieceBytes))
    guard let tail = try piece(file, from: start, count: Int(end - start)) else { return .gone }
    guard tail.last == Self.newline,
      let line = tail.dropLast().split(separator: Self.newline, omittingEmptySubsequences: false).last,
      case .observation(let observation) = ObservationLine.parse(line)
    else { return .open }
    return observation.data == .spoolClosed ? .closed : .open
  }

  // MARK: Lines

  /// Frees what the system holds of a piece with the piece itself, so a loop never holds more than one.
  private nonisolated func piece(_ file: SpoolFile, from offset: Int64, count: Int) throws -> Data? {
    try autoreleasepool { try files.read(file, from: offset, count: count) }
  }

  /// `nil` when there is nothing more to store for now.
  private func nextBatch(_ file: SpoolFile, from start: Int64, _ isAbandoned: Bool) throws -> SpoolBatch? {
    guard let piece = try piece(file, from: start, count: Self.pieceBytes), !piece.isEmpty else { return nil }
    if let lastNewline = piece.lastIndex(of: Self.newline) {
      return batch(file, of: piece[...lastNewline], from: start)
    }
    if piece.count == Self.pieceBytes {
      return try skipLongLine(file, from: start, isAbandoned)
    }
    guard isAbandoned else { return nil }
    let isOversized = ObservationLine.parse(piece) == .skipped(.oversized)
    return batch(file, skipping: isOversized ? .oversized : .damaged, from: start, to: start + Int64(piece.count))
  }

  private func batch(_ file: SpoolFile, of lines: Data, from start: Int64) -> SpoolBatch {
    let receivedAt = now()
    var observations: [Observation] = []
    var issues: [IngestIssue] = []
    var lineStart = lines.startIndex
    while let lineEnd = lines[lineStart...].firstIndex(of: Self.newline) {
      switch ObservationLine.parse(lines[lineStart..<lineEnd]) {
      case .observation(let observation):
        observations.append(observation)
      case .skipped(let reason):
        let offset = start + Int64(lineStart - lines.startIndex)
        issues.append(IngestIssue(file: file.name.text, offset: offset, reason: reason, at: receivedAt))
      }
      lineStart = lineEnd + 1
    }
    return SpoolBatch(
      file: file.name.text, observations: observations, issues: issues, position: start + Int64(lines.count),
      receivedAt: receivedAt)
  }

  private func batch(
    _ file: SpoolFile, skipping reason: IngestIssueReason, from start: Int64, to end: Int64
  ) -> SpoolBatch {
    let receivedAt = now()
    let issue = IngestIssue(file: file.name.text, offset: start, reason: reason, at: receivedAt)
    return SpoolBatch(file: file.name.text, observations: [], issues: [issue], position: end, receivedAt: receivedAt)
  }

  private func skipLongLine(_ file: SpoolFile, from start: Int64, _ isAbandoned: Bool) throws -> SpoolBatch? {
    var end = start + Int64(Self.pieceBytes)
    while let piece = try piece(file, from: end, count: Self.pieceBytes) {
      if let newline = piece.firstIndex(of: Self.newline) {
        let next = end + Int64(newline - piece.startIndex) + 1
        return batch(file, skipping: .oversized, from: start, to: next)
      }
      if piece.isEmpty { return isAbandoned ? batch(file, skipping: .oversized, from: start, to: end) : nil }
      end += Int64(piece.count)
    }
    return nil
  }
}
