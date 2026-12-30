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
///
/// One import runs at a time, and it tells its progress while it does.
public actor HistoryImporter {
  private let history: OpencodeHistory
  private let observations: any ObservationStoring
  private let imports: any ImportStoring
  private let now: @Sendable () -> Int64
  private let paceMilliseconds: Int64

  private var tasks: [Int: Task<ImportSummary, any Error>] = [:]
  private var taskCount = 0
  private var listeners: [Int: AsyncStream<ImportProgress?>.Continuation] = [:]
  private var listenerCount = 0

  /// Of the import that runs, else of the last one that ended since the importer was made.
  public private(set) var progress: ImportProgress?

  // Writing to the database blocks, so it gets a queue of its own.
  private let queue = DispatchSerialQueue(label: "history-importer")
  public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

  /// The imports that run or wait for the one that runs.
  var importsPending: Int { tasks.count }

  /// A stream of its own for each caller, which starts with `progress` as it is now. While sessions are read it gives an
  /// update at most once in the pace; a change of the phase is always given. A listener that is slow gets the latest.
  public var updates: AsyncStream<ImportProgress?> {
    listenerCount += 1
    let id = listenerCount
    let (stream, continuation) = AsyncStream.makeStream(of: ImportProgress?.self, bufferingPolicy: .bufferingNewest(1))
    continuation.yield(progress)
    listeners[id] = continuation
    continuation.onTermination = { [weak self] _ in
      Task { await self?.forget(listener: id) }
    }
    return stream
  }

  /// `now` gives milliseconds since 1970 in UTC. `pace` is the shortest time between two updates while sessions are read,
  /// in milliseconds.
  public init(
    opencode: any OpencodeRunning, observations: any ObservationStoring, imports: any ImportStoring,
    pace: Int64 = 700, now: @escaping @Sendable () -> Int64
  ) {
    history = OpencodeHistory(opencode: opencode)
    self.observations = observations
    self.imports = imports
    self.paceMilliseconds = pace
    self.now = now
  }

  /// Imports the range, up to this moment at most; the summary names what was covered. An import that is asked for
  /// while another one runs starts after it. Cancelling the caller stops the import.
  ///
  /// A session whose messages cannot be read is skipped as a whole. Throws, without a record, when the range has nothing
  /// to cover, when the sessions cannot be listed, when the store fails, and when the task is cancelled.
  public func run(range: TimeRange) async throws -> ImportSummary {
    let current = begin(range)
    return try await withTaskCancellationHandler {
      try await current.value
    } onCancel: {
      current.cancel()
    }
  }

  /// Begins an import that goes on whatever becomes of the caller, and returns at once. false while an import runs.
  public func start(range: TimeRange) -> Bool {
    guard tasks.isEmpty else { return false }
    _ = begin(range)
    return true
  }

  /// Ends the import that runs, as `failed(.stopped)`, and those that wait for it.
  public func stop() {
    for task in tasks.values { task.cancel() }
  }

  private func begin(_ range: TimeRange) -> Task<ImportSummary, any Error> {
    let previous = tasks[taskCount]
    taskCount += 1
    let id = taskCount
    let current = Task {
      defer { tasks[id] = nil }
      _ = await previous?.result
      try Task.checkCancellation()
      return try await importSessions(of: range)
    }
    tasks[id] = current
    return current
  }

  private func forget(listener id: Int) {
    listeners[id] = nil
  }

  private func show(_ shown: ImportProgress) {
    progress = shown
    for listener in listeners.values { listener.yield(shown) }
  }

  /// A failure is told apart by where it was thrown.
  private func failing<Result>(
    _ failure: ImportFailure, of range: TimeRange, _ work: () async throws -> Result
  ) async throws -> Result {
    do {
      return try await work()
    } catch {
      let reason = error is CancellationError || Task.isCancelled ? ImportFailure.stopped : failure
      show((progress ?? .listing(range)).ended(.failed(reason, at: now())))
      throw error
    }
  }

  private func importSessions(of asked: TimeRange) async throws -> ImportSummary {
    // A record of what has not happened yet would drop it when it is recorded.
    let range = TimeRange(start: asked.start, end: min(asked.end, now()))
    guard range.start < range.end else {
      show(ImportProgress.listing(asked).ended(.failed(.nothingToCover, at: now())))
      throw HistoryImportError.nothingToCover(asked)
    }
    show(.listing(asked))
    let earlier = try await failing(.storeFailed, of: asked) { try imports.imports() }
    let listed = try await failing(.opencodeFailed, of: asked) { try await history.sessions() }
    let taken = listed.filter { $0.session?.isTaken(for: range) ?? true }
    var tally = Tally(asked: asked, total: taken.count, pace: paceMilliseconds, now: now())
    show(tally.progress(.reading))

    var stored: Set<String> = []
    var observationsStored = 0
    var skipped = Dictionary(uniqueKeysWithValues: ImportSkipReason.allCases.map { ($0, 0) })

    for item in taken {
      try await failing(.storeFailed, of: asked) { try Task.checkCancellation() }
      tally.began(at: now())
      var isSkipped = true
      if let session = item.session {
        switch try await failing(.storeFailed, of: asked, { try await read(session, range: range, earlier: earlier) }) {
        case .found(let found):
          observationsStored += try await failing(.storeFailed, of: asked) {
            try observations.insert(found, receivedAt: now())
          }
          stored.insert(session.id)
          isSkipped = false
        case .skipped(let reason):
          skipped[reason, default: 0] += 1
        }
      } else {
        skipped[.unexpectedOutput, default: 0] += 1
      }
      if let update = tally.advanced(item.session, isSkipped: isSkipped, at: now()) { show(update) }
    }

    try await failing(.storeFailed, of: asked) {
      try Task.checkCancellation()
      try imports.recordImport(range: range, sessionIDs: stored, at: now())
    }
    let summary = ImportSummary(
      range: range, sessionsStored: stored.count, observationsStored: observationsStored, skipped: skipped)
    show(tally.progress(.finished(summary, at: now())))
    return summary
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

/// What one import counts while it reads, and when it gives an update.
private struct Tally {
  let asked: TimeRange
  let total: Int
  let pace: Int64
  private(set) var done = 0
  private(set) var skipped = 0
  private(set) var recent: [ImportedSession] = []
  private var lastGiven: Int64
  private var firstReadAt: Int64?
  private var timeLeft = TimeLeft.notYet

  init(asked: TimeRange, total: Int, pace: Int64, now: Int64) {
    self.asked = asked
    self.total = total
    self.pace = pace
    lastGiven = now
  }

  mutating func began(at now: Int64) {
    firstReadAt = firstReadAt ?? now
  }

  /// Counts the entry, and gives the update when the pace allows one.
  mutating func advanced(_ session: PastSession?, isSkipped: Bool, at now: Int64) -> ImportProgress? {
    done += 1
    if isSkipped { skipped += 1 }
    guard now - lastGiven >= pace else { return nil }
    lastGiven = now
    if let session {
      recent = Array(
        ([ImportedSession(title: session.facts.title, createdAt: session.createdAt)] + recent)
          .prefix(ImportProgress.mostRecent))
    }
    timeLeft = TimeLeft.next(done: done, total: total, elapsed: now - (firstReadAt ?? now), before: timeLeft)
    return progress(.reading)
  }

  func progress(_ phase: ImportPhase) -> ImportProgress {
    ImportProgress(
      range: asked, phase: phase, sessionsDone: done, sessionsTotal: total, sessionsSkipped: skipped, recent: recent,
      secondsLeft: phase == .reading ? timeLeft.seconds : nil)
  }
}
