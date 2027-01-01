import Foundation
import Testing
import TrackerConfig
import TrackerCore

/// What several changes of the app leave whose writes did not happen, and what the next look makes of it. A new service
/// starts on the same store and files.
@Suite struct SequenceTests {
  private static let one = handText(rate: "101")
  private static let oneWithFolder = handText(rate: "101", folder: "/example/work")

  /// Version 1 of origin `file`, and versions of the app with the rates 102 and so on, all written.
  private func bench(versions: Int) async throws -> (ServiceBench, ConfigService) {
    let bench = try ServiceBench([(sample(rate: 101), Self.one)], file: Self.one, kept: Self.one)
    let service = bench.service()
    for version in 1..<versions {
      #expect(
        try await service.submit(sample(rate: Decimal(101 + version)), appliesFrom: nil, versionInForce: version)
          == .accepted(version: version + 1))
    }
    return (bench, service)
  }

  private func text(_ version: Int) -> String {
    version == 1 ? Self.one : appText(sample(rate: Decimal(100 + version)))
  }

  /// Starts a new service, and checks that it stores no version, and what file and store hold then.
  @discardableResult
  private func expect(
    _ bench: ServiceBench, afterAStart file: String, inForce version: Int?, state: ConfigFileState = .current
  ) async throws -> ConfigService {
    let stored = bench.store.versions.count
    bench.disk.fail([])
    bench.forgetWrites()
    let service = bench.service()
    try await service.start()
    await bench.settle(service)
    #expect(bench.store.versions.count == stored)
    #expect(bench.store.writes == (state == .conflict ? [] : [.hash(sha(file))]))
    #expect(bench.disk.text() == file)
    #expect(try bench.store.connection(Power()).configHistory().inForce?.version == version)
    #expect(await service.overview.state == state)
    #expect(try bench.statusText("version") == version.map(String.init))
    return service
  }

  @Test func anUndoAfterAnUndoAndASubmitGoesBackToTheVersionBefore() async throws {
    let (bench, service) = try await bench(versions: 3)
    #expect(try await service.undo(version: 3, versionInForce: 3) == .undone(.holds(.version)))
    #expect(try await service.submit(sample(rate: 104), appliesFrom: nil, versionInForce: 2) == .accepted(version: 4))
    bench.disk.fail([.config])
    #expect(try await service.undo(version: 4, versionInForce: 4) == .undone(.notWritten))
    #expect(bench.disk.text() == text(4))
    try await expect(bench, afterAStart: text(2), inForce: 2)
  }

  @Test func twoSubmitsWithoutAWriteBringTheLatestText() async throws {
    let (bench, service) = try await bench(versions: 1)
    bench.disk.fail([.config])
    #expect(try await service.submit(sample(rate: 102), appliesFrom: nil, versionInForce: 1) == .accepted(version: 2))
    #expect(try await service.submit(sample(rate: 103), appliesFrom: nil, versionInForce: 2) == .accepted(version: 3))
    #expect(bench.disk.text() == text(1))
    try await expect(bench, afterAStart: text(3), inForce: 3)
  }

  @Test func anUndoAndASubmitWithoutAWriteBringTheLatestText() async throws {
    let (bench, service) = try await bench(versions: 3)
    bench.disk.fail([.config])
    #expect(try await service.undo(version: 3, versionInForce: 3) == .undone(.notWritten))
    #expect(try await service.submit(sample(rate: 104), appliesFrom: nil, versionInForce: 2) == .accepted(version: 4))
    #expect(bench.disk.text() == text(3))
    try await expect(bench, afterAStart: text(4), inForce: 4)
  }

  @Test func anUndoOfTheOnlyVersionBringsTheStarterText() async throws {
    let (bench, service) = try await bench(versions: 1)
    bench.disk.fail([.config])
    #expect(try await service.undo(version: 1, versionInForce: 1) == .undone(.notWritten))
    #expect(bench.disk.text() == text(1))
    try await expect(bench, afterAStart: emptyText, inForce: nil)
  }

  @Test func anEditOverASubmitThatWasNotWrittenIsAConflict() async throws {
    let (bench, service) = try await bench(versions: 1)
    bench.disk.fail([.config])
    #expect(try await service.submit(sample(rate: 102), appliesFrom: nil, versionInForce: 1) == .accepted(version: 2))
    bench.disk.save(Self.oneWithFolder)
    let next = try await expect(bench, afterAStart: Self.oneWithFolder, inForce: 2, state: .conflict)
    #expect(await next.overview.conflict?.changes.contains(rateChange("102", "101")) == true)
  }

  @Test func anEditOverAnUndoThatWasNotWrittenIsAConflict() async throws {
    let (bench, service) = try await bench(versions: 2)
    bench.disk.fail([.config])
    #expect(try await service.undo(version: 2, versionInForce: 2) == .undone(.notWritten))
    let edit = text(2) + "ignoredFolders: [/example/play]\n"
    bench.disk.save(edit)
    try await expect(bench, afterAStart: edit, inForce: 1, state: .conflict)
  }

  @Test func anEditThatLacksANewClientIsAConflictWithAnIssue() async throws {
    let (bench, service) = try await bench(versions: 1)
    bench.disk.fail([.config])
    #expect(
      try await service.submit(sample(rate: 101, second: true), appliesFrom: nil, versionInForce: 1)
        == .accepted(version: 2))
    bench.disk.save(Self.oneWithFolder)
    let next = try await expect(bench, afterAStart: Self.oneWithFolder, inForce: 2, state: .conflict)
    #expect(await next.overview.conflict?.issues.map(\.code) == [.removedID])
    #expect(
      try await next.resolveConflict(keep: .file, file: .text(sha256: sha(Self.oneWithFolder))) == .fileInvalid)
  }

  @Test func aTextPutBackAndTheSameValuesAgainStayInForce() async throws {
    let (bench, service) = try await bench(versions: 2)
    bench.disk.fail([.config])
    #expect(try await service.undo(version: 2, versionInForce: 2) == .undone(.notWritten))
    #expect(bench.disk.text() == text(2))
    bench.disk.save(text(1))
    #expect(try await service.submit(sample(rate: 102), appliesFrom: nil, versionInForce: 1) == .accepted(version: 3))
    #expect(bench.disk.text() == text(1))
    #expect(bench.store.hash == sha(text(1)))
    try await expect(bench, afterAStart: text(2), inForce: 3)
  }
}
