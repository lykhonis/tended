import Foundation
import Testing
import TrackerCollect
import TrackerCore

/// The reader stops soon after its task is cancelled, and the next one goes on from there.
@Suite struct SpoolStopTests {
  private let bench: SpoolBench
  private let first = Samples.name(process: Samples.gone, instance: Samples.firstInstance)
  private let second = Samples.name(process: Samples.gone, instance: Samples.secondInstance)

  init() throws {
    bench = try SpoolBench()
  }

  /// Runs a reader that is cancelled while it stores its first batch.
  private func readUntilCancelled(then work: @escaping @Sendable () throws -> Void = {}) async throws -> Int {
    let calls = Counter()
    let store = StoreRecorder(
      bench.store,
      beforeStore: { _ in
        _ = calls.next()
        withUnsafeCurrentTask { $0?.cancel() }
        try work()
      })
    let reader = bench.reader(store: store)
    try await Task { try await reader.run() }.value
    return calls.next() - 1
  }

  @Test func itStopsBetweenTwoFiles() async throws {
    try bench.write(first, Samples.line("a"))
    try bench.write(second, Samples.line("b"))
    #expect(try await readUntilCancelled() == 1)
    #expect(try bench.ids() == ["a"])
    #expect(try bench.names().contains(second))
    try await bench.read()
    #expect(try bench.ids() == ["a", "b"])
    #expect(try bench.names().isEmpty)
  }

  @Test func itStopsBetweenTwoBatchesAndLosesNothing() async throws {
    let ids = (0..<8).map { "event-\($0)" }
    let title = String(repeating: "x", count: 60_000)
    try bench.write(first, ids.map { Samples.line($0, title: title) }.reduce(Data(), +))
    #expect(try await readUntilCancelled() == 1)
    #expect(try bench.ids().count < ids.count)
    #expect(try bench.names() == [first])
    try await bench.read()
    #expect(try bench.ids().sorted() == ids)
    #expect(try bench.names().isEmpty)
    #expect(bench.failures.isEmpty)
  }

  @Test func afterAFailedStoreItTriesNoOtherFile() async throws {
    try bench.write(first, Samples.line("a"))
    try bench.write(second, Samples.line("b"))
    #expect(try await readUntilCancelled { throw StopError() } == 1)
    #expect(try bench.names() == [first, second].sorted())
    #expect(bench.failures == [Failure(file: first, error: "StopError()")])
  }
}
