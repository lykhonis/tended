import Foundation
import TrackerCore

public enum HistoryImportError: Error, Equatable {
  /// The range is empty or starts in the future.
  case nothingToCover(TimeRange)
}

/// Stores what opencode knows of the past, mostly for a time in which nothing was recorded. Of the runs recorded in the
/// range it keeps what opencode's messages cannot show. It only reads from opencode.
///
/// Each session is stored in one transaction, and the record of the import comes last. An import that stops before has
/// no record, so everything recorded stays in use, and running it again stores what is missing.
public actor HistoryImporter {
  private let history: OpencodeHistory
  private let observations: any ObservationStoring
  private let imports: any ImportStoring
  private let now: @Sendable () -> Int64
  private var latest: Task<ImportSummary, any Error>?

  // Writing to the database blocks, so it gets a queue of its own.
  private let queue = DispatchSerialQueue(label: "history-importer")
  public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

  /// `now` gives milliseconds since 1970 in UTC.
  public init(
    opencode: any OpencodeRunning, observations: any ObservationStoring, imports: any ImportStoring,
    now: @escaping @Sendable () -> Int64
  ) {
    history = OpencodeHistory(opencode: opencode)
    self.observations = observations
    self.imports = imports
    self.now = now
  }

  /// Imports the range, up to this moment at most; the summary names what was covered. An import that is asked for
  /// while another one runs starts after it.
  ///
  /// A session whose messages cannot be read is skipped as a whole. Throws, without a record, when the range has nothing
  /// to cover, when the sessions cannot be listed, when the store fails, and when the task is cancelled.
  public func run(range: TimeRange) async throws -> ImportSummary {
    let previous = latest
    let current = Task {
      _ = await previous?.result
      try Task.checkCancellation()
      return try await importSessions(of: range)
    }
    latest = current
    return try await withTaskCancellationHandler {
      try await current.value
    } onCancel: {
      current.cancel()
    }
  }

  private func importSessions(of asked: TimeRange) async throws -> ImportSummary {
    // A record of what has not happened yet would drop it when it is recorded.
    let range = TimeRange(start: asked.start, end: min(asked.end, now()))
    guard range.start < range.end else { throw HistoryImportError.nothingToCover(asked) }
    let earlier = try imports.imports()
    var stored: Set<String> = []
    var observationsStored = 0
    var skipped = Dictionary(uniqueKeysWithValues: ImportSkipReason.allCases.map { ($0, 0) })

    for listed in try await history.sessions() {
      guard let session = listed.session else {
        skipped[.unexpectedOutput, default: 0] += 1
        continue
      }
      guard session.isTaken(for: range) else { continue }
      switch try await read(session, range: range, earlier: earlier) {
      case .found(let found):
        observationsStored += try observations.insert(found, receivedAt: now())
        stored.insert(session.id)
      case .skipped(let reason):
        skipped[reason, default: 0] += 1
      }
    }

    try Task.checkCancellation()
    try imports.recordImport(range: range, sessionIDs: stored, at: now())
    return ImportSummary(
      range: range, sessionsStored: stored.count, observationsStored: observationsStored, skipped: skipped)
  }

  private enum Reading {
    case found([Observation])
    case skipped(ImportSkipReason)
  }

  /// Throws only what stops the import.
  private func read(
    _ session: PastSession, range: TimeRange, earlier: [ImportRecord]
  ) async throws -> Reading {
    let messages: [PastMessage]
    do {
      messages = try await history.messages(of: session)
    } catch OpencodeError.unexpectedOutput {
      return .skipped(.unexpectedOutput)
    } catch {
      try Task.checkCancellation()
      return .skipped(.commandFailed)
    }

    let kinds: [ObservationKind] = [.promptSent, .runStarted, .runAlive, .runEnded]
    let recorded = try observations.observations(
      ObservationQuery(kinds: Set(kinds.map(\.rawValue)), sessionIDs: [session.id]))
    return .found(
      SessionImport(of: session, messages: messages, range: range, recorded: recorded, earlier: earlier).observations)
  }
}
