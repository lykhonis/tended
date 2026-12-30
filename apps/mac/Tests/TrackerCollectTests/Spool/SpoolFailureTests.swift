import Foundation
import Testing
import TrackerCollect
import TrackerCore

/// A failure is reported with its file, stops no other file, and is tried again.
@Suite struct SpoolFailureTests {
  private let bench: SpoolBench
  private let first = Samples.name(process: Samples.gone, instance: Samples.firstInstance)
  private let second = Samples.name(process: Samples.gone, instance: Samples.secondInstance)

  init() throws {
    bench = try SpoolBench()
    try bench.write(first, Samples.line("a"))
    try bench.write(second, Samples.line("b"))
  }

  @Test func aFailedStoreIsTriedAgainAtTheNextChange() async throws {
    let calls = Counter()
    let failing = StoreRecorder(bench.store, beforeStore: { _ in if calls.next() == 1 { throw StopError() } })
    try await bench.read(
      store: failing,
      then: { [bench, first] () throws in
        #expect(try bench.ids() == ["b"])
        #expect(try bench.names() == [first])
        #expect(bench.failures == [Failure(file: first, error: "StopError()")])
      })
    #expect(try bench.ids() == ["a", "b"])
    #expect(try bench.names().isEmpty)
    #expect(bench.failures.count == 1)
  }

  @Test func aFailedStoreIsTriedAgainAtTheNextStart() async throws {
    try await bench.read(
      store: StoreRecorder(bench.store, beforeStore: { [first] in if $0.file == first { throw StopError() } }))
    #expect(try bench.ids() == ["b"])
    try await bench.read()
    #expect(try bench.ids() == ["a", "b"])
    #expect(bench.failures == [Failure(file: first, error: "StopError()")])
  }

  @Test func aFailedDeleteIsTriedAgainAndStoresNothingTwice() async throws {
    try bench.allowWriting(false)
    try await bench.read(then: { [bench, first, second] in
      #expect(try bench.ids() == ["a", "b"])
      #expect(bench.failures.map(\.file) == [first, second])
      #expect(try bench.names() == [first, second])
      #expect(try bench.store.spoolFiles() == [first, second])
      try bench.allowWriting(true)
    })
    #expect(bench.recorder.batches.count == 2)
    #expect(bench.failures.count == 2)
    #expect(try bench.names().isEmpty)
    #expect(try bench.store.spoolFiles().isEmpty)
  }

  @Test func aFailedForgettingIsTriedAgainAtTheNextChange() async throws {
    let calls = Counter()
    let failing = StoreRecorder(bench.store, beforeForget: { _ in if calls.next() == 1 { throw StopError() } })
    try await bench.read(
      store: failing,
      then: { [bench, first] () throws in
        #expect(try bench.names().isEmpty)
        #expect(try bench.store.spoolFiles() == [first])
        #expect(bench.failing == [.cleaning(first)])
      })
    #expect(try bench.store.spoolFiles().isEmpty)
    #expect(bench.failing.isEmpty)
  }

  /// A file without content never gets a position, so nothing in the store tells of it.
  @Test func anEmptyFileThatCouldNotBeDeletedIsNoFailureOnceItIsGone() async throws {
    let empty = Samples.name(process: Samples.gone, instance: "112233445566")
    try bench.write(empty)
    try bench.allowWriting(false)
    try await bench.read(then: { [bench, first, second] in
      #expect(bench.failing == [.cleaning(empty), .cleaning(first), .cleaning(second)])
      try bench.allowWriting(true)
      try FileManager.default.removeItem(atPath: bench.path(empty))
    })
    #expect(bench.failing.isEmpty)
  }

  @Test func aFileThatCannotBeReadStopsNoOther() async throws {
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: bench.path(first))
    try await bench.read()
    #expect(try bench.ids() == ["b"])
    #expect(try bench.names() == [first])
    #expect(bench.failures.map(\.file) == [first])
  }

  @Test func aFilePutBackAfterItWasForgottenStopsNoOther() async throws {
    try bench.append(first, Samples.half)
    let content = try Data(contentsOf: URL(filePath: bench.path(first)))
    try await bench.read()
    try #require(try bench.names().isEmpty)
    try bench.write(first, content)
    try bench.write(second, Samples.line("c"))
    try await bench.read()
    #expect(try bench.ids() == ["a", "b", "c"])
    #expect(try bench.names() == [first])
    #expect(bench.failures.map(\.file) == [first])
  }

  @Test func aWatchThatCannotStartIsAnError() async throws {
    struct Broken: FolderWatching {
      func changes() throws -> AsyncStream<Void> { throw StopError() }
    }
    await #expect(throws: StopError.self) { try await bench.reader(watcher: Broken()).run() }
  }
}
