import Foundation
import Testing
import TrackerCollect
import TrackerCore
import TrackerTestSupport

@testable import TrackerApp

@Suite(.timeLimit(.minutes(1))) struct InventedImportTests {
  private static let range = TimeRange(start: 0, end: 86_400_000)

  @Test func itReachesTheFinishItIsAskedFor() async throws {
    let waits = SharedValue<[Duration]>([])
    let importer = InventedImport(
      end: .finished, now: { 7 }, wait: { duration in waits.update { $0.append(duration) } })
    let updates = await importer.updates
    #expect(await importer.start(range: Self.range))
    for await _ in updates where await !importer.isRunning { break }
    let last = try #require(await importer.progress)
    let summary = ImportSummary(
      range: Self.range, sessionsStored: 60, observationsStored: 0,
      skipped: Dictionary(uniqueKeysWithValues: ImportSkipReason.allCases.map { ($0, 0) }))
    #expect(last.phase == .finished(summary, at: 7))
    #expect(last.sessionsDone == 60 && last.sessionsTotal == 60)
    #expect(last.recent.map(\.title) == ["Sample session 60", "Sample session 59", "Sample session 58"])
    #expect(waits.value == [.seconds(3)] + Array(repeating: .milliseconds(500), count: 60))
  }

  @Test func itReachesTheFailureItIsAskedForAndCanBeTriedAgain() async throws {
    let importer = InventedImport(end: .failed, now: { 7 }, wait: { _ in })
    for _ in 0..<2 {
      let updates = await importer.updates
      #expect(await importer.start(range: Self.range))
      for await _ in updates where await !importer.isRunning { break }
      #expect(await importer.progress?.phase == .failed(.opencodeFailed, at: 7))
    }
    let progress = try #require(await importer.progress)
    #expect(0 < progress.sessionsDone && progress.sessionsDone < 60)
  }

  @Test func itStartsByItselfFiveSecondsAfterTheApp() async throws {
    let waits = SharedValue<[Duration]>([])
    let importer = InventedImport(
      end: .finished, now: { 86_400_000 * 60 }, wait: { duration in waits.update { $0.append(duration) } })
    importer.startSoon()
    for await progress in await importer.updates {
      if case .finished = progress?.phase { break }
    }
    #expect(waits.value.prefix(2) == [.seconds(5), .seconds(3)])
  }

  @Test func itRunsOnceAtATimeAndEndsWhenItIsStopped() async {
    let importer = InventedImport(end: .finished, now: { 7 }, wait: { _ in try await Task.sleep(for: .seconds(600)) })
    let updates = await importer.updates
    #expect(await importer.start(range: Self.range))
    #expect(await !importer.start(range: Self.range))
    await importer.stop()
    for await _ in updates where await !importer.isRunning { break }
    #expect(await importer.progress?.phase == .failed(.stopped, at: 7))
  }

  @Test func itKnowsNoStore() throws {
    let source = try String(
      contentsOf: Self.sources.appending(path: "TrackerApp/PopoverImport/InventedImport.swift"), encoding: .utf8)
    #expect(source.matches(of: /Stor(?:e|ing)\b|Database|FileManager|write\(/).isEmpty)
  }

  @Test func itsNameIsOnlyInDebugBuilds() throws {
    var filesWithIt: Set<String> = []
    for folder in ["TrackerApp", "TrackerAppMain"] {
      let root = Self.sources.appending(path: folder)
      for path in try FileManager.default.subpathsOfDirectory(atPath: root.path) where path.hasSuffix(".swift") {
        let source = try String(contentsOf: root.appending(path: path), encoding: .utf8)
        #expect(!Self.linesOfReleaseBuilds(source).contains { $0.contains("InventedImport") }, "\(path)")
        if source.contains("InventedImport") { filesWithIt.insert(path) }
      }
    }
    #expect(filesWithIt == ["PopoverImport/InventedImport.swift", "Launch.swift"])
  }

  @Test(arguments: [
    ("a\n#if DEBUG\nb\n#endif\nc", ["a", "c"]),
    ("#if DEBUG\nb\n#else\nc\n#endif", ["c"]),
    ("  #if DEBUG\n#if os(macOS)\nb\n#else\nc\n#endif\nd\n  #endif\ne", ["e"]),
    ("#if os(macOS)\na\n#if DEBUG\nb\n#endif\n#endif", ["a"]),
    ("#if !DEBUG\na\n#endif", ["a"]),
    ("#if DEBUG || BETA\na\n#endif", ["a"]),
  ])
  func findsTheLinesOfReleaseBuilds(source: String, lines: [String]) {
    #expect(Self.linesOfReleaseBuilds(source) == lines)
  }

  private static let sources = Repository.macApp.appending(path: "Sources")

  private static func linesOfReleaseBuilds(_ source: String) -> [String] {
    var isDebugOnly: [Bool] = []
    var found: [String] = []
    for line in source.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) {
      if line.hasPrefix("#if") {
        isDebugOnly.append(line == "#if DEBUG")
      } else if line.hasPrefix("#else") {
        isDebugOnly[isDebugOnly.count - 1] = false
      } else if line.hasPrefix("#endif") {
        isDebugOnly.removeLast()
      } else if !isDebugOnly.contains(true) {
        found.append(line)
      }
    }
    return found
  }
}

@Suite struct ImporterChoiceTests {
  private static let sandboxes: [String?] = [nil, "", "/sandbox"]
  private static let ends: [String?] = [nil, "", "finished", "failed", "Finished", "finished ", "1", "true"]

  @Test(arguments: sandboxes, ends)
  func aReleaseBuildGetsTheRealImporter(sandbox: String?, invented: String?) {
    #expect(ImporterChoice.choose(isDebugBuild: false, sandbox: sandbox, invented: invented) == .real)
  }

  @Test(arguments: [nil, ""], ends)
  func withoutASandboxTheImporterIsReal(sandbox: String?, invented: String?) {
    #expect(ImporterChoice.choose(isDebugBuild: true, sandbox: sandbox, invented: invented) == .real)
  }

  @Test(arguments: ends.filter { $0 != "finished" && $0 != "failed" })
  func withoutAnEndItKnowsTheImporterIsReal(invented: String?) {
    #expect(ImporterChoice.choose(isDebugBuild: true, sandbox: "/sandbox", invented: invented) == .real)
  }

  @Test(arguments: [("finished", InventedEnd.finished), ("failed", .failed)])
  func withAllThreeItIsInvented(invented: String, end: InventedEnd) {
    #expect(ImporterChoice.choose(isDebugBuild: true, sandbox: "/sandbox", invented: invented) == .invented(end))
  }
}
