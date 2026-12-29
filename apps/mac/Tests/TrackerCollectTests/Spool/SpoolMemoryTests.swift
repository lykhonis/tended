import Foundation
import Testing
import TrackerCollect
import TrackerCore

/// Each test reads 128 MB in a process of its own, because the other tests move the memory of this one by more than
/// the limit.
@Suite struct SpoolMemoryTests {
  @Test func aLongLineIsNotHeldWhileItIsSkipped() async {
    await #expect(processExitsWith: .success) {
      let run = try MemoryRun()
      try run.writeZeros(Samples.name(), count: MemoryRun.readBytes)
      try run.bench.append(Samples.name(), Samples.newline, Samples.line("a"))
      try await run.bench.read(files: run.files)
      #expect(run.growth.bytes < MemoryRun.limit)
      #expect(run.bench.recorder.issues.map(\.reason) == [.oversized])
      #expect(try run.bench.ids() == ["a"])
    }
  }

  @Test func theFilesOfOnePassAreNotHeldTogether() async {
    await #expect(processExitsWith: .success) {
      let run = try MemoryRun()
      let count = MemoryRun.readBytes / SpoolReader.pieceBytes
      for index in 0..<count {
        let name = Samples.name(instance: String(format: "%012x", index))
        try run.writeZeros(name, count: SpoolReader.pieceBytes - 1)
        try run.bench.append(name, Samples.newline)
      }
      try await run.bench.read(files: run.files)
      #expect(run.growth.bytes < MemoryRun.limit)
      #expect(run.bench.recorder.issues.count == count)
      #expect(run.bench.failures.isEmpty)
    }
  }
}

/// A bench whose files record the memory of the process before each read.
private struct MemoryRun {
  static let readBytes = 128 * 1024 * 1024
  static let limit: UInt64 = 24 * 1024 * 1024

  let bench: SpoolBench
  let growth = MemoryGrowth()
  let files: FilesRecorder

  init() throws {
    bench = try SpoolBench()
    files = FilesRecorder(bench.files, beforeRead: { [growth] _ in try growth.sample() })
  }

  /// Writes zeros that take no space on the disk.
  func writeZeros(_ name: String, count: Int) throws {
    try bench.write(name)
    let handle = try FileHandle(forWritingTo: URL(filePath: bench.path(name)))
    defer { try? handle.close() }
    try handle.truncate(atOffset: UInt64(count))
  }
}
