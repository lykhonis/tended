import Foundation
import Testing
import TrackerCollect
import TrackerCore
import TrackerTestSupport

@Suite struct SpoolReadingTests {
  private let bench: SpoolBench
  private let name = Samples.name()

  init() throws {
    bench = try SpoolBench()
  }

  @Test func everyValidLineOfTheFixtureIsStored() async throws {
    let content = try Data(contentsOf: Fixtures.url("spool/v1/valid.jsonl"))
    let expected = try content.split(separator: UInt8(ascii: "\n")).map { line in
      guard case .observation(let observation) = ObservationLine.parse(line) else { throw StopError() }
      return observation
    }
    try bench.write(name, content)
    try await bench.read()
    #expect(try bench.store.observations(ObservationQuery()) == expected.sorted { ($0.at, $0.id) < ($1.at, $1.id) })
    #expect(try bench.store.spoolPosition(file: name) == Int64(content.count))
    #expect(bench.recorder.issues.isEmpty)
    #expect(bench.failures.isEmpty)
  }

  @Test(arguments: [IngestIssueReason.notJSON, .unsupportedVersion, .unknownKind, .wrongShape, .oversized])
  func anInvalidLineIsRecordedAndReadingContinues(reason: IngestIssueReason) async throws {
    let first = Samples.line("a")
    let invalid = try Data(contentsOf: Fixtures.url("spool/v1/invalid/\(reason.rawValue).jsonl"))
    let line = invalid.last == UInt8(ascii: "\n") ? invalid : invalid + Samples.newline
    try bench.write(name, first, line, Samples.line("b"))
    try await bench.read()
    #expect(try bench.ids() == ["a", "b"])
    #expect(bench.recorder.issues == [issue(at: first.count, reason)])
    #expect(try bench.store.ingestHealth().issues[reason] == 1)
    #expect(bench.failures.isEmpty)
  }

  @Test func aStoredLineIsNotReadAgainAndALineAddedLaterIs() async throws {
    try bench.write(name, Samples.line("a"))
    try await bench.read(then: { [bench, name] in try bench.append(name, Samples.line("b")) }, {})
    try await bench.read()
    #expect(try bench.ids() == ["a", "b"])
    #expect(bench.recorder.batches.map { $0.observations.map(\.id) } == [["a"], ["b"]])
  }

  @Test func anIdentifierInTwoFilesIsStoredOnceAndTheFirstReadIsKept() async throws {
    try bench.write(Samples.name(instance: Samples.secondInstance), Samples.line("a", at: 2), Samples.line("c"))
    try bench.write(Samples.name(instance: Samples.firstInstance), Samples.line("a", at: 1), Samples.line("b"))
    try await bench.read()
    #expect(
      try bench.store.observations(ObservationQuery()) == [Samples.run("a", at: 1), Samples.run("b"), Samples.run("c")])
  }

  @Test func aLastLineWithoutANewlineWaitsForItsWriter() async throws {
    let line = Samples.line("b")
    try bench.write(name, Samples.line("a"), line.prefix(20))
    try await bench.read(
      then: {},
      { [bench, name] in
        #expect(try bench.ids() == ["a"])
        try bench.append(name, line.dropFirst(20))
      })
    #expect(try bench.ids() == ["a", "b"])
    #expect(bench.recorder.issues.isEmpty)
  }

  @Test func aLastLineWithoutANewlineIsDamagedOnceItsProcessIsGone() async throws {
    let first = Samples.line("a")
    try bench.write(name, first, Samples.half)
    try await bench.read()
    #expect(bench.recorder.issues.isEmpty)
    try await bench.read(processExists: { _ in false }, then: {})
    try await bench.read(processExists: { _ in false })
    #expect(bench.recorder.issues == [issue(at: first.count, .damaged)])
    #expect(try bench.names().isEmpty)
    #expect(bench.failures.isEmpty)
  }

  @Test func aLastLineWithoutANewlineIsDamagedOnceItsWriterStartedALaterFile() async throws {
    let later = Samples.name(startedAt: 1001)
    let first = Samples.line("a")
    try bench.write(name, first, Samples.half)
    try await bench.read(then: { [bench] in try bench.write(later, Samples.line("b")) }, {})
    #expect(bench.recorder.issues == [issue(at: first.count, .damaged)])
    #expect(try bench.ids() == ["a", "b"])
    #expect(try bench.names() == [later])
  }

  @Test func aLongLineIsSkippedAsOversizedWithOnePieceInMemory() async throws {
    let first = Samples.line("a")
    try bench.write(name, first, Samples.filler(10_000_000), Samples.newline, Samples.line("b"))
    let files = FilesRecorder(bench.files)
    try await bench.read(files: files)
    #expect(try bench.ids() == ["a", "b"])
    #expect(bench.recorder.issues == [issue(at: first.count, .oversized)])
    #expect(files.largestRead == SpoolReader.pieceBytes)
  }

  @Test(arguments: [65_537, SpoolReader.pieceBytes, SpoolReader.pieceBytes + 1, 10_000_000])
  func aLongLastLineWaitsForItsWriterAndIsThenOversized(length: Int) async throws {
    let first = Samples.line("a")
    try bench.write(name, first, Samples.filler(length))
    let files = FilesRecorder(bench.files)
    try await bench.read(files: files, then: {})
    #expect(bench.recorder.issues.isEmpty)
    #expect(try bench.store.spoolPosition(file: name) == Int64(first.count))
    try await bench.read(files: files, processExists: { _ in false })
    #expect(bench.recorder.issues == [issue(at: first.count, .oversized)])
    #expect(files.largestRead == SpoolReader.pieceBytes)
    #expect(try bench.names().isEmpty)
  }

  @Test func aLineThatGrowsWhileItIsReadIsNotTakenAsLong() async throws {
    let line = Samples.line("a")
    try bench.write(name, line.prefix(20))
    let reads = Counter()
    let files = FilesRecorder(
      bench.files,
      beforeRead: { [bench, name] _ in if reads.next() == 2 { try bench.append(name, line.dropFirst(20)) } })
    try await bench.read(files: files, then: { [bench, name] in try bench.append(name, Samples.line("b")) }, {})
    #expect(try bench.ids() == ["a", "b"])
    #expect(bench.recorder.issues.isEmpty)
  }

  private func issue(at offset: Int, _ reason: IngestIssueReason) -> IngestIssue {
    IngestIssue(file: name, offset: Int64(offset), reason: reason, at: 5000)
  }
}
