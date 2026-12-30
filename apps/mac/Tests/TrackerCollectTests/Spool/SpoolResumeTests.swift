import Foundation
import Testing
import TrackerCollect
import TrackerCore
import TrackerTestSupport

/// Reading can stop anywhere and start again.
@Suite struct SpoolResumeTests {
  private struct Rows: Equatable {
    let observations: [Observation]
    let issues: [IngestIssue]
    let position: Int64?
  }

  private let name = Samples.name()

  @Test(arguments: 0..<60 as Range<UInt64>)
  func readingInPartsStoresTheSameRowsAsReadingOnce(seed: UInt64) async throws {
    var generator = SeededGenerator(seed: seed)
    let content = content(using: &generator)
    let cuts = (0..<Int.random(in: 1...4, using: &generator))
      .map { _ in Int.random(in: 0...content.count, using: &generator) }.sorted()
    let whole = try SpoolBench()
    let parts = try SpoolBench()

    try whole.write(name, content)
    try await whole.read()

    try parts.write(name, content.prefix(cuts[0]))
    try await parts.read()
    for (start, end) in zip(cuts, cuts.dropFirst() + [content.count]) {
      try parts.append(name, content[start..<end])
      try await parts.read()
    }
    #expect(try rows(parts) == rows(whole))

    try await whole.read(processExists: { _ in false })
    try await parts.read(processExists: { _ in false })
    #expect(try rows(parts) == rows(whole))
    let left = whole.recorder.issues.contains(where: \.reason.canBeReadLater) ? [name] : []
    #expect(try whole.names().isEmpty && parts.names().isEmpty)
    #expect(try whole.asideNames() == left && parts.asideNames() == left)
    #expect(whole.failures.isEmpty && parts.failures.isEmpty)
  }

  @Test(arguments: [true, false], 1...4)
  func aStopAtABatchStoresNothingTwiceAndLosesNothing(isStored: Bool, stopAt: Int) async throws {
    let bench = try SpoolBench()
    let lines = (0..<30).map { Samples.line("id-\($0)", title: String(repeating: "x", count: 50_000)) }
    let invalid = Data("[]\n".utf8)
    try bench.write(name, lines.reduce(Data()) { $0 + $1 + invalid })
    let calls = Counter()
    let stop: @Sendable (SpoolBatch) throws -> Void = { _ in if calls.next() == stopAt { throw StopError() } }
    let stopping =
      isStored ? StoreRecorder(bench.store, afterStore: stop) : StoreRecorder(bench.store, beforeStore: stop)

    try await bench.read(store: stopping)
    try #require(bench.failures == [Failure(file: name, error: "StopError()")])
    #expect(stopping.batches.count == (isStored ? stopAt : stopAt - 1))
    #expect(try bench.ids().count < lines.count)

    try await bench.read()
    #expect(try Set(bench.ids()) == Set((0..<30).map { "id-\($0)" }))
    #expect((stopping.batches + bench.recorder.batches).flatMap(\.observations).count == lines.count)
    #expect(try bench.store.ingestHealth().issues[.wrongShape] == lines.count)
    #expect(bench.failures.count == 1)
  }

  @Test func aStopBetweenTheDeleteAndTheForgettingLeavesAPositionThatTheNextStartForgets() async throws {
    let bench = try SpoolBench()
    try bench.write(name, Samples.line("a"), Samples.closed)
    try await bench.read(store: StoreRecorder(bench.store, beforeForget: { _ in throw StopError() }))
    #expect(try bench.names().isEmpty)
    #expect(try bench.store.spoolFiles() == [name])
    try await bench.read()
    #expect(try bench.store.spoolFiles().isEmpty)
    #expect(try bench.ids() == ["a", "closed-\(Samples.firstInstance)"])
  }

  @Test func theStartForgetsOnlyThePositionsOfFilesThatAreGone() async throws {
    let bench = try SpoolBench()
    let other = Samples.name(instance: Samples.secondInstance)
    try bench.write(name, Samples.line("a"))
    try bench.write(other, Samples.line("b"))
    try await bench.read()
    try FileManager.default.removeItem(atPath: bench.path(other))
    try await bench.read()
    #expect(try bench.store.spoolFiles() == [name])
  }

  @Test func aFolderThatCannotBeListedForgetsNoPosition() async throws {
    let bench = try SpoolBench()
    try bench.write(name, Samples.line("a"), Samples.half)
    try await bench.read()
    let away = bench.spool + ".away"
    try FileManager.default.moveItem(atPath: bench.spool, toPath: away)
    try await bench.read()
    #expect(try bench.store.spoolFiles() == [name])
    #expect(bench.failures.map(\.file) == [bench.spool])
    try FileManager.default.moveItem(atPath: away, toPath: bench.spool)
    try await bench.read(processExists: { _ in false })
    #expect(try bench.ids() == ["a"])
    #expect(bench.recorder.issues.map(\.reason) == [.damaged])
    #expect(bench.failures.count == 1)
  }

  private func rows(_ bench: SpoolBench) throws -> Rows {
    let issues = bench.recorder.issues
    #expect(try bench.store.ingestHealth().issues.values.reduce(0, +) == issues.count)
    return Rows(
      observations: try bench.store.observations(ObservationQuery()), issues: issues,
      position: try bench.store.spoolPosition(file: name))
  }

  private func content(using generator: inout SeededGenerator) -> Data {
    let lines = (0..<Int.random(in: 1...30, using: &generator)).map { index in
      switch Int.random(in: 0..<12, using: &generator) {
      case 0: Samples.newline
      case 1: Samples.half + Samples.newline
      case 2: Samples.line("id-\(index)", kind: "run.paused", data: "{}")
      case 3: Samples.line("id-\(index)", kind: "run.ended", data: "{}")
      case 4: Samples.filler(Int.random(in: 65_537...300_000, using: &generator)) + Samples.newline
      case 5: Samples.line("id-0")
      case 6: Samples.line("id-\(index)", title: String(repeating: "é", count: 30_000))
      default: Samples.line("id-\(index)", at: Int64(index), title: "Größe 測試")
      }
    }
    let tail = [Data(), Samples.half, Samples.filler(70_000), Samples.filler(300_000)]
    return lines.reduce(Data(), +) + tail[Int.random(in: 0..<tail.count, using: &generator)]
  }
}
