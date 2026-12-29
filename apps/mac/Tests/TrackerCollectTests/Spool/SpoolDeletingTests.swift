import Foundation
import Testing
import TrackerCollect
import TrackerCore

@Suite struct SpoolDeletingTests {
  private let bench: SpoolBench
  private let name = Samples.name()

  init() throws {
    bench = try SpoolBench()
  }

  @Test func aClosedFileIsDeletedAlthoughItsProcessLives() async throws {
    try bench.write(name, Samples.line("a"), Samples.closed)
    try await bench.read()
    #expect(try bench.names().isEmpty)
    #expect(try bench.store.spoolFiles().isEmpty)
    #expect(try bench.ids() == ["a", "closed-\(Samples.firstInstance)"])
  }

  @Test func aClosedFileThatWasReadBeforeAStopIsDeletedAtTheNextStart() async throws {
    try bench.write(name, Samples.line("a"), Samples.closed)
    let files = FilesRecorder(bench.files, beforeDelete: { _ in throw StopError() })
    try await bench.read(files: files)
    #expect(try bench.names() == [name])
    try await bench.read()
    #expect(try bench.names().isEmpty)
    #expect(try bench.store.spoolFiles().isEmpty)
  }

  @Test(arguments: [Samples.line("b"), Samples.half, Samples.newline])
  func aFileWithAnythingAfterTheClosingLineStays(rest: Data) async throws {
    try bench.write(name, Samples.closed, rest)
    try await bench.read(then: {})
    #expect(try bench.names() == [name])
    #expect(bench.reader().status().liveServerWriters == 1)
  }

  @Test func anOpenFileOfALivingProcessStaysAndIsReadAgainAfterItGrows() async throws {
    try bench.write(name, Samples.line("a"))
    try await bench.read(then: { [bench, name] in
      #expect(try bench.names() == [name])
      try bench.append(name, Samples.line("b"))
    })
    #expect(try bench.names() == [name])
    #expect(try bench.ids() == ["a", "b"])
  }

  @Test func aNewFileOfALivingProcessIsLeftWhileItIsEmpty() async throws {
    try bench.write(name)
    try await bench.read(then: { [bench, name] in try bench.append(name, Samples.line("a")) })
    #expect(try bench.names() == [name])
    #expect(try bench.ids() == ["a"])
  }

  @Test func aLaterFileOfTheSameWriterLetsTheOlderBeDeleted() async throws {
    let later = Samples.name(startedAt: 10_000)
    try bench.write(name, Samples.line("a"))
    try bench.write(later, Samples.line("b"))
    try await bench.read()
    #expect(try bench.names() == [later])
    #expect(try bench.ids() == ["a", "b"])
  }

  @Test func aNewerWriterInTheSameProcessDoesNotLetTheOlderBeDeleted() async throws {
    let newer = Samples.name(instance: Samples.secondInstance, startedAt: 2000)
    let terminal = Samples.name("tui", startedAt: 2000)
    for file in [name, newer, terminal] { try bench.write(file, Samples.line(file)) }
    try await bench.read(then: {})
    #expect(try bench.names() == [name, newer, terminal].sorted())
  }

  @Test func aFileWhoseProcessIsGoneIsDeletedAfterItsLastLine() async throws {
    let finished = Samples.name(process: Samples.gone)
    let empty = Samples.name(process: Samples.gone, instance: Samples.secondInstance)
    try bench.write(finished, Samples.line("a"), Samples.half)
    try bench.write(empty)
    try await bench.read()
    #expect(try bench.names().isEmpty)
    #expect(try bench.ids() == ["a"])
    #expect(bench.recorder.issues.map(\.reason) == [.damaged])
  }

  @Test func aFileThatIsNotReadToTheEndIsNotDeleted() async throws {
    let file = Samples.name(process: Samples.gone)
    try bench.write(file, Samples.line("a"))
    let deletes = Counter()
    let files = FilesRecorder(
      bench.files,
      beforeDelete: { [bench] _ in if deletes.next() == 1 { try bench.append(file, Samples.line("b")) } })
    try await bench.read(
      files: files,
      then: { [bench] () throws in
        #expect(try bench.names() == [file])
        #expect(try bench.store.spoolFiles() == [file])
      })
    #expect(try bench.names().isEmpty)
    #expect(try bench.ids() == ["a", "b"])
  }

  @Test func aLineWrittenJustBeforeTheProcessEndedIsRead() async throws {
    try bench.write(name, Samples.line("a"))
    try await bench.read(processExists: { [bench, name] _ in
      do { try bench.append(name, Samples.line("b")) } catch { Issue.record(error) }
      return false
    })
    #expect(try bench.names().isEmpty)
    #expect(try bench.ids() == ["a", "b"])
  }

  @Test func aFileThatDisappearsAfterTheListingIsPassedOver() async throws {
    let other = Samples.name(instance: Samples.secondInstance)
    try bench.write(name, Samples.line("a"))
    try bench.write(other, Samples.line("b"))
    let files = FilesRecorder(
      bench.files,
      beforeRead: { [bench, name] file in
        if file.name.text == name, try bench.names().contains(name) {
          try FileManager.default.removeItem(atPath: bench.path(name))
        }
      })
    try await bench.read(files: files)
    #expect(try bench.ids() == ["b"])
    #expect(bench.failures.isEmpty)
  }

  @Test func onlyRegularFilesWithASpoolFileNameAreReadOrDeleted() async throws {
    let outside = bench.spool + ".outside.jsonl"
    let content = Samples.line("a") + Samples.closed
    try content.write(to: URL(filePath: outside))
    let link = Samples.name(process: Samples.gone, startedAt: 1)
    let folder = Samples.name(process: Samples.gone, startedAt: 2)
    let pipe = Samples.name(process: Samples.gone, startedAt: 3)
    try FileManager.default.createSymbolicLink(atPath: bench.path(link), withDestinationPath: outside)
    try FileManager.default.createDirectory(atPath: bench.path(folder), withIntermediateDirectories: false)
    try bench.write("\(folder)/\(name)", content)
    try #require(mkfifo(bench.path(pipe), 0o600) == 0)
    try bench.write("notes.jsonl", content)
    let before = try bench.names()
    try await bench.read(then: {})
    #expect(try bench.names() == before)
    #expect(before.count == 4)
    #expect(try bench.ids().isEmpty)
    #expect(try bench.store.spoolFiles().isEmpty)
    #expect(try Data(contentsOf: URL(filePath: outside)) == content)
    #expect(try Data(contentsOf: URL(filePath: bench.path("\(folder)/\(name)"))) == content)
    #expect(bench.failures.isEmpty)
  }
}
