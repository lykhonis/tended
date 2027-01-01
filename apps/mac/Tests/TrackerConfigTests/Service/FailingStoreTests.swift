import Testing
import TrackerConfig
import TrackerCore

@Suite struct FailingStoreTests {
  private static let first = handText(rate: "100")
  private static let second = appText(sample(rate: 110))

  private func expectNothing(
    _ call: (ConfigService) async throws -> Void, thenWorks: (ConfigService) async throws -> Bool,
    failing: Set<MemoryStore.Call>, kept: String = second
  ) async throws {
    let bench = try ServiceBench(
      [(sample(rate: 100), Self.first), (sample(rate: 110), Self.second)], file: Self.second, kept: kept)
    let service = bench.service()
    if kept == Self.second { try await service.look() }
    bench.forgetWrites()
    let before = await service.overview
    bench.store.fail(failing)
    await #expect(throws: StoreFailure.self) { try await call(service) }
    #expect(bench.store.writes.isEmpty)
    #expect(bench.disk.writes.isEmpty)
    #expect(await service.overview == before)
    bench.store.fail([])
    #expect(try await thenWorks(service))
  }

  @Test(arguments: [Set([MemoryStore.Call.appendVersion]), [.read]])
  func submitThrowsAndChangesNothing(failing: Set<MemoryStore.Call>) async throws {
    try await expectNothing(
      { _ = try await $0.submit(sample(rate: 130), appliesFrom: "2026-04-01", versionInForce: 2) },
      thenWorks: {
        try await $0.submit(sample(rate: 130), appliesFrom: "2026-04-01", versionInForce: 2) == .accepted(version: 3)
      }, failing: failing)
  }

  @Test(arguments: [Set([MemoryStore.Call.appendAction]), [.read]])
  func undoAndApplyFromThrowAndChangeNothing(failing: Set<MemoryStore.Call>) async throws {
    try await expectNothing(
      { _ = try await $0.undo(version: 2, versionInForce: 2) },
      thenWorks: { try await $0.undo(version: 2, versionInForce: 2) == .undone(.holds(.version)) },
      failing: failing)
    try await expectNothing(
      { _ = try await $0.applyFrom(version: 2, day: "2026-04-01") },
      thenWorks: { try await $0.applyFrom(version: 2, day: "2026-04-01") == .applied },
      failing: failing)
  }

  /// Without the hash of the file, a later stop could make an edit of what is only an unwritten change.
  @Test func nothingIsStoredWhenTheHashOfTheFileCannotBeKeptFirst() async throws {
    try await expectNothing(
      { _ = try await $0.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 2) },
      thenWorks: {
        try await $0.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 2) == .accepted(version: 3)
      },
      failing: [.keepHash], kept: Self.first)
    try await expectNothing(
      { _ = try await $0.undo(version: 2, versionInForce: 2) },
      thenWorks: { try await $0.undo(version: 2, versionInForce: 2) == .undone(.holds(.version)) },
      failing: [.keepHash], kept: Self.first)
  }
}
