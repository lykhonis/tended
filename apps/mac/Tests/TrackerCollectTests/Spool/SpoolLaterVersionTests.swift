import Foundation
import Testing
import TrackerCollect
import TrackerCore

/// Lines that only a later version of the app understands stay in their file until such a version has read them. The
/// file goes out of the folder of the plugin as soon as its writer has ended.
@Suite struct SpoolLaterVersionTests {
  private let bench: SpoolBench
  private let name = Samples.name(process: Samples.gone)

  init() throws {
    bench = try SpoolBench()
  }

  private static let laterKind = Samples.line("later", kind: "run.paused", data: "{}")
  private static let laterVersion = Data(#"{"v":2,"id":"later"}"#.utf8) + Samples.newline

  @Test(arguments: [laterKind, laterVersion])
  func aFinishedFileWithSuchALineIsPutAside(line: Data) async throws {
    try bench.write(name, Samples.line("a"), line, Samples.line("b"))
    try await bench.read(then: {}, {})
    try await bench.read(then: {})
    // The plugin counts what is in its folder, and drops every line when that is too much.
    #expect(try bench.names().isEmpty)
    #expect(try bench.asideNames() == [name])
    #expect(try bench.store.spoolFiles() == [name])
    #expect(try bench.ids() == ["a", "b"])
    #expect(bench.recorder.issues.count == 1)
    #expect(try bench.store.ingestHealth().issues.values.reduce(0, +) == 1)
    #expect(bench.failures.isEmpty)
  }

  @Test func aFileThatIsStillWrittenIsNotPutAside() async throws {
    let open = Samples.name()
    try bench.write(open, Self.laterKind)
    try await bench.read(then: { [bench] () throws in
      #expect(try bench.names() == [open])
      try bench.append(open, Samples.line("b"), Samples.closed)
    })
    #expect(try bench.names().isEmpty)
    #expect(try bench.asideNames() == [open])
    #expect(try Set(bench.ids()) == ["b", "closed-\(Samples.firstInstance)"])
  }

  /// Another program has the process number of the writer now.
  @Test func aFilePutAsideIsNoLiveWriter() async throws {
    try bench.write(name, Self.laterKind)
    try await bench.read()
    let reader = bench.reader(processExists: { _ in true })
    #expect(reader.status().liveServerWriters == 0)
    try await reader.run()
    #expect(reader.status().liveServerWriters == 0)
    #expect(try bench.asideNames() == [name])
  }

  @Test func aStopBeforeOrAfterItIsPutAsideLosesNothing() async throws {
    try bench.write(name, Samples.line("a"), Self.laterKind)
    let before = FilesRecorder(bench.files, beforeAside: { _ in throw StopError() })
    try await bench.read(files: before)
    #expect(try bench.names() == [name])
    #expect(bench.failing == [.cleaning(name)])

    let after = FilesRecorder(
      bench.files,
      beforeAside: { [bench] in
        _ = try bench.files.putAside($0, ifSizeIs: $0.size)
        throw StopError()
      })
    try await bench.read(files: after)
    #expect(try bench.names().isEmpty && bench.asideNames() == [name])
    try await bench.read()
    #expect(bench.failing.isEmpty)
    #expect(try bench.asideNames() == [name])
    #expect(try bench.ids() == ["a"])
    #expect(bench.recorder.issues.count == 1)
  }

  @Test func aLineThatNoVersionCanReadLetsTheFileGo() async throws {
    try bench.write(
      name, Samples.line("a"), Data("[]\n".utf8), Data("{\n".utf8), Samples.filler(70_000), Samples.newline)
    try await bench.read()
    #expect(try bench.names().isEmpty)
    #expect(bench.recorder.issues.count == 3)
  }

  /// The file as an earlier version left it: read to its end, with an issue for the line it did not know.
  @Test(arguments: [true, false])
  func aLaterVersionStoresWhatAnEarlierOneSkippedAndDeletesTheFile(isAside: Bool) async throws {
    let known = [Samples.line("a"), Samples.line("skipped", title: "Größe 測試"), Samples.line("b")]
    try bench.write(name, known[0], known[1], known[2])
    let issue = IngestIssue(file: name, offset: Int64(known[0].count), reason: .unknownKind, at: 4000)
    _ = try bench.store.store(
      SpoolBatch(
        file: name, observations: [Samples.run("a"), Samples.run("b")], issues: [issue],
        position: Int64(known.map(\.count).reduce(0, +)), receivedAt: 4000))
    if isAside {
      for file in try bench.files.list() { #expect(try bench.files.putAside(file, ifSizeIs: file.size)) }
    }
    try await bench.read(processExists: { _ in isAside })
    #expect(try Set(bench.ids()) == ["a", "skipped", "b"])
    #expect(try bench.names().isEmpty && bench.asideNames().isEmpty)
    #expect(try bench.store.spoolFiles().isEmpty)
    #expect(bench.failures.isEmpty)
  }

  @Test func aFileThatIsStillWrittenGivesItsSkippedLinesToo() async throws {
    let open = Samples.name()
    let known = [Samples.line("skipped"), Samples.line("b")]
    try bench.write(open, known[0], known[1])
    let issue = IngestIssue(file: open, offset: 0, reason: .unsupportedVersion, at: 4000)
    _ = try bench.store.store(
      SpoolBatch(
        file: open, observations: [], issues: [issue], position: Int64(known[0].count), receivedAt: 4000))
    try await bench.read(then: { [bench] in try bench.append(open, Samples.line("c")) })
    #expect(try Set(bench.ids()) == ["skipped", "b", "c"])
    #expect(try bench.names() == [open])
    #expect(bench.recorder.issues.isEmpty)
  }

  @Test func aStopWhileItIsReadAgainLosesNothing() async throws {
    try bench.write(name, Samples.line("a"), Self.laterKind, Samples.line("b"))
    try await bench.read()
    let files = FilesRecorder(bench.files, beforeRead: { _ in throw StopError() })
    try await bench.read(files: files)
    #expect(try bench.asideNames() == [name])
    try await bench.read()
    #expect(try bench.asideNames() == [name])
    #expect(try bench.ids() == ["a", "b"])
  }

  @Test func aFolderOfFilesPutAsideThatCannotBeListedDoesNotStopTheSpool() async throws {
    try bench.write(name, Self.laterKind)
    try await bench.read()
    try allowReadingAside(false)
    defer { try? allowReadingAside(true) }
    let open = Samples.name()
    try bench.write(open, Samples.line("a"))
    try await bench.read()
    #expect(try bench.ids() == ["a"])
    #expect(bench.failing == [.listingAside])
    // Its position is still needed: the issues before it are stored already.
    #expect(try bench.store.spoolFiles() == [name, open])

    let reader = bench.reader()
    #expect(reader.status().liveServerWriters == 1)
    #expect(bench.failing == [.listingAside])
    try allowReadingAside(true)
    try await bench.read()
    #expect(bench.failing.isEmpty)
    #expect(try bench.asideNames() == [name])
    #expect(bench.recorder.issues.count == 1)
  }

  /// Another reader puts the file aside between the listing and the first read.
  @Test func aFileThatMovesAfterTheListingIsNotDeleted() async throws {
    try bench.write(name, Samples.line("a"), Self.laterKind)
    try await bench.read(files: FilesRecorder(bench.files, beforeAside: { _ in throw StopError() }))
    let reads = Counter()
    let files = FilesRecorder(
      bench.files,
      beforeRead: { [bench] in if reads.next() == 1 { _ = try bench.files.putAside($0, ifSizeIs: $0.size) } })
    try await bench.read(files: files, then: {}, {})
    #expect(try bench.names().isEmpty && bench.asideNames() == [name])
    #expect(try bench.ids() == ["a"])
  }

  private func allowReadingAside(_ allowed: Bool) throws {
    try FileManager.default.setAttributes([.posixPermissions: allowed ? 0o700 : 0o000], ofItemAtPath: bench.aside)
  }
}
