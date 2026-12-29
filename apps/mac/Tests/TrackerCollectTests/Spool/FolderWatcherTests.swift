import Foundation
import Testing
import TrackerCollect

@Suite(.serialized) struct FolderWatcherTests {
  private let bench: SpoolBench
  private let name = Samples.name()

  init() throws {
    bench = try SpoolBench()
  }

  @Test func anAppendedLineAndANewFileAreStoredWithinTwoSeconds() async throws {
    try bench.write(name, Samples.line("a"))
    try await whileReading {
      try await expectStored(["a"])
      try bench.append(name, Samples.line("b"))
      try await expectStored(["a", "b"])
      try bench.write(Samples.name(instance: Samples.secondInstance), Samples.line("c"))
      try await expectStored(["a", "b", "c"])
      try await Task.sleep(for: .seconds(1))
      try bench.append(name, Samples.line("d"))
      try await expectStored(["a", "b", "c", "d"])
    }
  }

  @Test func aFolderThatWasMadeAgainIsStillWatched() async throws {
    try bench.write(Samples.name(process: Samples.gone), Samples.line("first"))
    try await whileReading {
      try await expectStored(["first"])
      try FileManager.default.removeItem(atPath: bench.spool)
      try await Task.sleep(for: .seconds(1))
      try FileManager.default.createDirectory(atPath: bench.spool, withIntermediateDirectories: false)
      try await Task.sleep(for: .seconds(1))
      try bench.write(name, Samples.line("a"))
      try await expectStored(["a", "first"])
    }
  }

  private func whileReading(_ work: () async throws -> Void) async throws {
    let reader = bench.reader(watcher: FolderWatcher(folder: bench.spool))
    let running = Task { try await reader.run() }
    defer { running.cancel() }
    try await work()
    running.cancel()
    try await running.value
  }

  private func expectStored(_ ids: [String]) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now + .seconds(2)
    while try bench.ids() != ids, clock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
    #expect(try bench.ids() == ids)
  }
}
