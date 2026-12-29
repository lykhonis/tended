import Foundation
import Testing
import TrackerCollect
import TrackerCore

@Suite struct SpoolStatusTests {
  private let bench: SpoolBench

  init() throws {
    bench = try SpoolBench()
  }

  @Test func anEmptyFolderIsOkWithoutAWriter() {
    #expect(bench.reader().status() == SpoolStatus(folder: .ok, liveServerWriters: 0))
  }

  @Test func aMissingFolder() throws {
    try FileManager.default.removeItem(atPath: bench.spool)
    #expect(bench.reader().status() == SpoolStatus(folder: .missing, liveServerWriters: 0))
    try Data().write(to: URL(filePath: bench.spool))
    #expect(bench.reader().status() == SpoolStatus(folder: .missing, liveServerWriters: 0))
    #expect(bench.failures.isEmpty)
  }

  @Test func aFolderWithoutWriteAccess() throws {
    try bench.write(Samples.name(), Samples.line("a"))
    try bench.allowWriting(false)
    #expect(bench.reader().status() == SpoolStatus(folder: .notWritable, liveServerWriters: 1))
  }

  @Test func aTerminalPartIsNoServerWriter() throws {
    try bench.write(Samples.name("tui"), Samples.line("a"))
    #expect(bench.reader().status().liveServerWriters == 0)
  }

  @Test func eachOpenServerFileIsALiveWriter() async throws {
    try bench.write(Samples.name(instance: Samples.firstInstance), Samples.line("a"))
    try bench.write(Samples.name(instance: Samples.secondInstance), Samples.line("b"))
    #expect(bench.reader().status().liveServerWriters == 2)
    try await bench.read()
    #expect(bench.reader().status().liveServerWriters == 2)
  }

  @Test func aWriterThatCanAddNothingMoreIsNotAlive() throws {
    try bench.write(Samples.name(startedAt: 1000), Samples.line("a"))
    try bench.write(Samples.name(startedAt: 2000), Samples.line("b"))
    try bench.write(Samples.name(process: Samples.gone), Samples.line("c"))
    try bench.write(Samples.name(instance: Samples.secondInstance), Samples.closed)
    #expect(bench.reader().status().liveServerWriters == 1)
  }

  @Test func aFileThatDisappearsAfterTheListingIsNoLiveWriter() throws {
    let staying = Samples.name(instance: Samples.secondInstance)
    try bench.write(Samples.name(), Samples.line("a"))
    try bench.write(staying, Samples.line("b"))
    let files = FilesRecorder(
      bench.files,
      beforeRead: { [bench] file in
        if file.name.text != staying { try FileManager.default.removeItem(atPath: bench.path(file.name.text)) }
      })
    #expect(bench.reader(files: files).status() == SpoolStatus(folder: .ok, liveServerWriters: 1))
    #expect(bench.failures.isEmpty)
  }

  @Test func anEmptyFileOfALivingProcessIsALiveWriter() throws {
    try bench.write(Samples.name())
    #expect(bench.reader().status().liveServerWriters == 1)
  }
}
