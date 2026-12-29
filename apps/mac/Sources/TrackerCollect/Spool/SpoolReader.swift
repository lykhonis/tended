import Foundation
import TrackerCore

/// Moves the lines of the spool files into the store and deletes a file when all of it is stored and its writer can
/// add nothing more. The store holds the position in every file, so reading can stop anywhere and start again.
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
  private let onFailure: @Sendable (any Error, String) -> Void

  // Reading files and writing to the database block, so they get a queue of their own.
  private let queue = DispatchSerialQueue(label: "spool-reader")
  public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

  /// `now` gives milliseconds since 1970 in UTC. `onFailure` gets every error with the name of the file it concerns,
  /// or with the path of the folder when that could not be listed. A failed file is tried again at the next change.
  public init(
    files: any SpoolFiles,
    store: any ObservationStoring,
    watcher: any FolderWatching,
    processExists: @escaping @Sendable (Int32) -> Bool,
    now: @escaping @Sendable () -> Int64,
    onFailure: @escaping @Sendable (any Error, String) -> Void
  ) {
    self.files = files
    self.store = store
    self.watcher = watcher
    self.processExists = processExists
    self.now = now
    self.onFailure = onFailure
  }

  /// Reads what is there, then reads again after every change, until the task is cancelled. Then it finishes only the
  /// batch it is storing. Throws when the folder cannot be watched.
  public func run() async throws {
    let changes = try watcher.changes()
    if let found = list() {
      forgetPositions(except: found)
      read(found)
    }
    for await _ in changes {
      if let found = list() { read(found) }
    }
  }

  public nonisolated func status() -> SpoolStatus {
    let folder = files.folderState()
    guard folder != .missing, let found = list() else { return SpoolStatus(folder: folder, liveServerWriters: 0) }
    let latest = latestStarts(found)
    let live = found.filter { file in
      guard file.name.part == .server, !isAbandoned(file, latest) else { return false }
      return attempt(file.name.text) { try lastLine(file, end: file.size) == .open } ?? true
    }
    return SpoolStatus(folder: folder, liveServerWriters: live.count)
  }

  private nonisolated func list() -> [SpoolFile]? {
    attempt(files.folder) { try files.list() }
  }

  private nonisolated func attempt<Value>(_ file: String, _ work: () throws -> Value) -> Value? {
    do {
      return try work()
    } catch {
      onFailure(error, file)
      return nil
    }
  }

  private func forgetPositions(except found: [SpoolFile]) {
    let names = Set(found.map(\.name.text))
    for file in attempt(files.folder, store.spoolFiles)?.subtracting(names) ?? [] where !Task.isCancelled {
      attempt(file) { try store.forgetSpoolFile(file) }
    }
  }

  private func read(_ found: [SpoolFile]) {
    let latest = latestStarts(found)
    for file in found.sorted(by: { $0.name.text < $1.name.text }) where !Task.isCancelled {
      attempt(file.name.text) { try read(file, latest) }
    }
  }

  private func read(_ file: SpoolFile, _ latest: [String: Int64]) throws {
    // Asked before reading, so a line the writer added just before it was done is still read.
    let isAbandoned = isAbandoned(file, latest)
    var position = try store.spoolPosition(file: file.name.text) ?? 0
    while let batch = try autoreleasepool(invoking: { try nextBatch(file, from: position, isAbandoned) }) {
      _ = try store.store(batch)
      position = batch.position
      if Task.isCancelled { return }
    }
    guard try isAbandoned || lastLine(file, end: position) == .closed else { return }
    if try files.delete(file, ifSizeIs: position) { try store.forgetSpoolFile(file.name.text) }
  }

  // MARK: Whether the writer of a file can add nothing more

  private nonisolated func latestStarts(_ found: [SpoolFile]) -> [String: Int64] {
    Dictionary(found.map { ($0.name.writer, $0.name.startedAt) }, uniquingKeysWith: max)
  }

  private nonisolated func isAbandoned(_ file: SpoolFile, _ latest: [String: Int64]) -> Bool {
    latest[file.name.writer, default: 0] > file.name.startedAt || !processExists(file.name.processID)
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
