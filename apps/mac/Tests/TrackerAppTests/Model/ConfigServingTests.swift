import Foundation
import System
import Testing
import TrackerConfig
import TrackerCore
import TrackerStore

@testable import TrackerApp

private struct RefusingFiles: ConfigFiles {
  let folder: SystemConfigFiles
  let refused: Set<ConfigFile>

  var paths: ConfigPaths { folder.paths }
  func prepareFolder() throws { try folder.prepareFolder() }
  func read(_ file: ConfigFile) -> ConfigFileContent { folder.read(file) }
  func changes() throws -> AsyncStream<Set<String>> { try folder.changes() }

  func replace(_ file: ConfigFile, with content: Data, ifStill expected: ConfigFileContent?) throws -> Bool {
    guard !refused.contains(file) else { throw Errno.noSpace }
    return try folder.replace(file, with: content, ifStill: expected)
  }
}

extension ConfigService {
  static func real(
    in folder: String, refusing refused: Set<ConfigFile> = [],
    onSideWork: @escaping @Sendable (ConfigSideWork, Result<Void, any Error>) -> Void = { _, _ in }
  ) throws -> ConfigService {
    ConfigService(
      store: ConfigStore(database: try TrackerDatabase(path: "\(folder)/tracker.sqlite")),
      files: RefusingFiles(
        folder: SystemConfigFiles(folder: "\(folder)/home/config", applicationSupport: "\(folder)/support"),
        refused: refused),
      productName: "Example", now: { 1_768_521_000_000 }, timeZone: { .gmt }, wait: { _ in }, onFailure: { _ in },
      onSideWork: onSideWork)
  }
}

@Suite struct ConfigServingTests {
  private func withService(
    refusing refused: Set<ConfigFile> = [],
    onSideWork: @escaping @Sendable (ConfigSideWork, Result<Void, any Error>) -> Void = { _, _ in },
    _ work: (any ConfigServing) async throws -> Void
  ) async throws {
    try await withTemporaryFolder { folder in
      try await work(ConfigService.real(in: folder, refusing: refused, onSideWork: onSideWork))
    }
  }

  @Test func theServiceGivesEveryMemberOfTheProtocol() async throws {
    try await withService { config in
      try await config.start()
      #expect(await config.overview.versionInForce == 1)
      try await config.look()
      #expect(try await config.restoreFile(replacing: nil) == .restored(.starter))
      let document = ConfigDocument(
        settings: Config.empty.settings, clients: [], ignoredFolders: ["/work/private"], sharedFolders: [],
        ignoredSites: [], ignoredApps: [], capture: .defaults)
      #expect(try await config.submit(document, appliesFrom: "2026-01-10", versionInForce: 1) == .accepted(version: 2))
      #expect(try await config.applyFrom(version: 2, day: "2026-01-12") == .applied)
      #expect(await config.overview.notice?.appliesFrom == "2026-01-12")
      #expect(try await config.resolveConflict(keep: .app, file: .broken) == .fileChanged)
      #expect(try await config.undo(version: 2, versionInForce: 2) == .undone(.holds(.starter)))
      #expect(await config.overview.versionInForce == 1)
      for _ in 0..<2 { try await config.reviewCapture(through: 1) }
      #expect(await config.overview.captureWidenings.isEmpty)
    }
  }

  @Test func eachReadOfTheUpdatesGivesAStreamThatStartsWithThePresent() async throws {
    try await withService { config in
      try await config.start()
      let present = await config.overview
      for _ in 0..<2 {
        var updates = await config.updates.makeAsyncIterator()
        #expect(await updates.next() == present)
      }
    }
  }

  @Test func aSchemaThatCannotBeWrittenIsAFailureOfTheActivity() async throws {
    let activity = RecordingActivity()
    try await withService(refusing: [.schema], onSideWork: activity.report) { config in
      try await config.start()
      #expect(activity.failures.map(\.text) == ["A file beside the configuration file could not be written."])
      #expect(activity.isStoring)
    }
  }
}
