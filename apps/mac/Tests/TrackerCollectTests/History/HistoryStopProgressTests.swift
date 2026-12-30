import Foundation
import Testing
import TrackerCore

@testable import TrackerCollect

/// A stop, or a caller that is cancelled, ends the import as stopped, whenever it comes, and writes no record.
@Suite(.timeLimit(.minutes(2))) struct HistoryStopProgressTests {
  private static let three = HistoryProgressTests.sessions(3)

  private static func start(_ held: HeldImport) async -> Updates {
    var updates = await Updates(of: held.importer)
    _ = await updates.next()
    #expect(await held.importer.start(range: HistoryBench.range))
    _ = await updates.next()
    return updates
  }

  @Test func aStopAfterTheLastReadStopsTheRecord() async throws {
    let held = try HeldImport(Self.three, endOf: "ses_003")
    var updates = await Self.start(held)
    for _ in 0..<4 { await held.release() }
    await held.waitForEnd()
    await held.importer.stop()
    await held.releaseEnd()
    held.releaseRecord()

    let end = await updates.untilEnd()
    #expect(end?.phase == .failed(.stopped, at: time(30)))
    #expect(try held.bench.imports.imports().isEmpty)
    for session in Self.three.map(\.id) { #expect(try !held.bench.stored(session).isEmpty) }
  }

  @Test func aStopWhileListingEndsTheImportAtOnce() async throws {
    let held = try HeldImport(Self.three)
    var updates = await Self.start(held)
    await held.importer.stop()
    await held.releaseAll()

    let end = await updates.untilEnd()
    #expect(end?.phase == .failed(.stopped, at: time(30)))
    #expect(try held.bench.imports.imports().isEmpty)
    #expect(try held.bench.stored().isEmpty)
  }

  @Test func aCancelledCallerOfRunStopsTheImport() async throws {
    let held = try HeldImport(Self.three)
    var updates = await Updates(of: held.importer)
    _ = await updates.next()
    let caller = Task { try await held.importer.run(range: HistoryBench.range) }
    _ = await updates.next()
    caller.cancel()
    await held.releaseAll()

    await #expect(throws: CancellationError.self) { try await caller.value }
    #expect(await held.importer.progress?.phase == .failed(.stopped, at: time(30)))
    #expect(try held.bench.imports.imports().isEmpty)
  }

  @Test func aStopEndsTheImportsThatWaitToo() async throws {
    let held = try HeldImport(Self.three)
    var updates = await Self.start(held)
    let queued = Task { try await held.importer.run(range: HistoryBench.range) }
    while await held.importer.importsPending < 2 { await Task.yield() }
    await held.importer.stop()
    await held.releaseAll()

    await #expect(throws: CancellationError.self) { try await queued.value }
    #expect(await updates.untilEnd()?.phase == .failed(.stopped, at: time(30)))
    #expect(try held.bench.stored().isEmpty)
    #expect(try held.bench.imports.imports().isEmpty)
    #expect(await held.importer.importsPending == 0)
  }

  /// The last call that reads the first session does not notice the stop, and an entry that makes no call follows it.
  @Test func noEntryIsReadAfterAStopThatNoCallNoticed() async throws {
    let sessions = HistoryProgressTests.sessions(2)
    let list = FakeOpencode.list(sessions.map(\.json) + [#"{"id":"ses_001x"}"#], next: nil)
    let held = try HeldImport(sessions, endOf: "ses_001") { call in
      call.isSessionList && call.cursor == nil ? FakeOpencode.output(list) : nil
    }
    var updates = await Self.start(held)
    await held.release()
    await held.release()
    await held.waitForEnd()
    await held.importer.stop()
    await held.releaseAll()

    let end = await updates.untilEnd()
    #expect(end?.phase == .failed(.stopped, at: time(30)))
    #expect(end?.sessionsDone == 1)
    #expect(end?.sessionsSkipped == 0)
    #expect(held.opencode.calls.allSatisfy { $0.sessionID != "ses_002" })
    #expect(try held.bench.imports.imports().isEmpty)
  }
}
