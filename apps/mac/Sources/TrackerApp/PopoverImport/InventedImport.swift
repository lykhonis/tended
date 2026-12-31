#if DEBUG
  import TrackerCollect
  import TrackerCore

  public actor InventedImport: HistoryImporting {
    private static let total = 60
    private static let doneWhenItFails = 40
    private static let halfADay: Int64 = 43_200_000

    public private(set) var progress: ImportProgress?
    private let end: InventedEnd
    private let now: @Sendable () -> Int64
    private let wait: @Sendable (Duration) async throws -> Void
    private var playing: Task<Void, Never>?
    private var listeners: [AsyncStream<ImportProgress?>.Continuation] = []

    public init(
      end: InventedEnd, now: @escaping @Sendable () -> Int64,
      wait: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
      self.end = end
      self.now = now
      self.wait = wait
    }

    var isRunning: Bool { playing != nil }

    public var updates: AsyncStream<ImportProgress?> {
      let (updates, listener) = AsyncStream.makeStream(of: ImportProgress?.self, bufferingPolicy: .bufferingNewest(1))
      listener.yield(progress)
      listeners.append(listener)
      return updates
    }

    public nonisolated func startSoon() {
      Task {
        guard (try? await wait(.seconds(5))) != nil else { return }
        let now = now()
        _ = await start(range: TimeRange(start: now - Int64(Self.total) * Self.halfADay, end: now))
      }
    }

    public func start(range: TimeRange) -> Bool {
      guard playing == nil else { return false }
      playing = Task { await play(range) }
      return true
    }

    public func stop() { playing?.cancel() }

    private func play(_ range: TimeRange) async {
      var done = 0
      var ended: ImportPhase
      do {
        show(.listing, range, done: 0)
        try await wait(.seconds(3))
        while done < (end == .failed ? Self.doneWhenItFails : Self.total) {
          show(.reading, range, done: done)
          try await wait(.milliseconds(500))
          done += 1
        }
        ended = end == .failed ? .failed(.opencodeFailed, at: now()) : .finished(summary(range), at: now())
      } catch {
        ended = .failed(.stopped, at: now())
      }
      playing = nil
      show(ended, range, done: done)
    }

    private func summary(_ range: TimeRange) -> ImportSummary {
      ImportSummary(
        range: range, sessionsStored: Self.total, observationsStored: 0,
        skipped: Dictionary(uniqueKeysWithValues: ImportSkipReason.allCases.map { ($0, 0) }))
    }

    private func show(_ phase: ImportPhase, _ range: TimeRange, done: Int) {
      let recent = stride(from: done, to: max(0, done - ImportProgress.mostRecent), by: -1).map {
        ImportedSession(title: "Sample session \($0)", createdAt: range.start + Int64($0 - 1) * Self.halfADay)
      }
      let shown = ImportProgress(
        range: range, phase: phase, sessionsDone: done, sessionsTotal: phase == .listing ? nil : Self.total,
        sessionsSkipped: 0, recent: recent,
        secondsLeft: phase == .reading && done >= TimeLeft.fewestSessions ? 60 : nil)
      progress = shown
      for listener in listeners { listener.yield(shown) }
    }
  }
#endif
