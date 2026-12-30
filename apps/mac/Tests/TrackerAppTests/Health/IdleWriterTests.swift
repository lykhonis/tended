import Foundation
import Testing
import TrackerCollect
import TrackerCore
import TrackerStore

@testable import TrackerApp

/// A server writer that comes and goes, through the real reader and the real store to what the owner sees.
@MainActor @Suite struct IdleWriterTests {
  private let bench: Bench

  init() throws { bench = try Bench() }

  @Test func aWriterThatClosesIsReadyAndANewOneRecords() async throws {
    let first = Bench.name("0a1b2c3d4e5f", startedAt: 1000)
    try bench.write(first, Bench.line("opened-0a1b2c3d4e5f", "spool.opened"), Bench.run("a"))
    try await bench.whileFollowing { model in
      await model.check()
      #expect(model.status == .known(.recording))

      try bench.write(first, Bench.run("b"), Bench.line("closed-0a1b2c3d4e5f", "spool.closed"))
      await until { model.status != .known(.recording) }
      #expect(model.status == .known(.ready))
      #expect(model.overview.title == "Ready" && model.overview.problem == nil)
      #expect(model.menuBarIndicator == .ready)
      await until { bench.names().isEmpty }
      await model.refresh()
      #expect(model.status == .known(.ready))

      try bench.write(
        Bench.name("5f4e3d2c1b0a", startedAt: 2000), Bench.line("opened-5f4e3d2c1b0a", "spool.opened"), Bench.run("c"))
      await until { model.status == .known(.recording) }
      #expect(model.status == .known(.recording))
      #expect(bench.installer.calls == [.check])
      let query = ObservationQuery(kinds: [ObservationKind.runStarted.rawValue])
      await until { (try? bench.store.observations(query).count) == 3 }
      #expect(try bench.store.observations(query).map(\.id) == ["a", "b", "c"])
    }
  }

  /// opencode came back, lists the plugin as active, and no writer appears.
  @Test func opencodeIsAskedAgainWhenItsProcessIsAnother() async throws {
    try bench.write(Bench.name("0a1b2c3d4e5f", startedAt: 1000), Bench.run("a"))
    try await bench.whileFollowing { model in
      await model.check()
      #expect(model.status == .known(.recording))

      bench.living.value = 202
      await bench.looks.again()
      await until { !model.isChecking }
      #expect(model.status == .known(.notWriting))
      #expect(bench.installer.calls == [.check, .check])
    }
  }

  @Test func anOpencodeThatDiedLeavesACalmState() async throws {
    try bench.write(Bench.name("0a1b2c3d4e5f", startedAt: 1000), Bench.run("a"))
    try await bench.whileFollowing { model in
      await model.check()
      bench.installer.set { $0.check = .success(.notAsked) }
      bench.living.value = nil
      await bench.looks.again()
      await until { !model.isChecking }
      #expect(bench.installer.calls == [.check, .check])
      #expect(model.status == .known(.ready))
    }
  }

  /// The location of the owner writes, and that of the check, which started later, was idle and is unloaded. Then
  /// opencode dies, and the new one cannot load the plugin.
  @Test func aDeathAfterTheLastWriterClosedIsNotTakenForAnIdlePlugin() async throws {
    let check = Bench.name("5f4e3d2c1b0a", startedAt: 2000)
    try bench.write(Bench.name("0a1b2c3d4e5f", startedAt: 1000), Bench.run("a"))
    try bench.write(check, Bench.line("opened-5f4e3d2c1b0a", "spool.opened"))
    try await bench.whileFollowing { model in
      await model.check()
      try bench.write(check, Bench.line("closed-5f4e3d2c1b0a", "spool.closed"))
      await until { !bench.names().contains(check) }
      await model.refresh()
      await bench.looks.again()
      #expect(model.status == .known(.recording))
      #expect(bench.installer.calls == [.check])

      bench.living.value = 202
      bench.installer.set { $0.check = .success(.loadFailed(message: "no such export")) }
      await bench.looks.again()
      await until { !model.isChecking }
      #expect(model.status == .known(.plugin(.loadFailed(message: "no such export"))))
      #expect(bench.installer.calls == [.check, .check])
    }
  }

  @Test func anActivePluginWithoutAWriterIsAFaultUntilItWrites() async throws {
    try await bench.whileFollowing { model in
      await model.check()
      #expect(model.status == .known(.notWriting))
      try bench.write(Bench.name("0a1b2c3d4e5f", startedAt: 1000), Bench.run("a"))
      await until { model.status == .known(.recording) }
      #expect(model.status == .known(.recording))
    }
  }
}

/// A spool folder and a database of their own, with the real reader between them and the model.
@MainActor private final class Bench {
  let store: ObservationStore
  let installer = FakeInstaller()
  let activity = RecordingActivity()
  /// The only process there is, which is opencode.
  let living = SharedValue<Int32?>(101)
  let looks = Looks()
  private let model: HealthModel
  private let reader: SpoolReader
  private let root: URL
  private let spool: URL

  init() throws {
    root = FileManager.default.temporaryDirectory.appending(path: "tracker-idle-\(UUID().uuidString)")
    spool = root.appending(path: "spool")
    try FileManager.default.createDirectory(at: spool, withIntermediateDirectories: true)
    let folder = spool.path(percentEncoded: false)
    store = ObservationStore(
      database: try TrackerDatabase(path: root.appending(path: "tracker.sqlite").path(percentEncoded: false)))
    let now: @Sendable () -> Int64 = { Int64(Date.now.timeIntervalSince1970 * 1000) }
    let reader = SpoolReader(
      files: SystemSpoolFiles(folder: folder, asideFolder: root.appending(path: "aside").path(percentEncoded: false)),
      store: store, watcher: FolderWatcher(folder: folder),
      processExists: { [living] in living.value == $0 }, now: now,
      untilRetry: { try await Task.sleep(for: .seconds(600)) },
      onStored: activity.stored, report: activity.report)
    self.reader = reader
    model = HealthModel(
      store: store, installer: installer, spoolStatus: { reader.status() },
      opencodeProcess: { [living] in living.value }, untilNextLook: looks.next, activity: activity,
      paths: AppPaths(bundleName: "Tended Dev", homeDirectory: "/Users/sample"), preferences: MemoryPreferences(),
      canChangePlugin: true, now: now)
  }

  func whileFollowing(_ steps: (HealthModel) async throws -> Void) async throws {
    let reading = Task { [reader] in try await reader.run() }
    let following = Task { [model] in await model.follow() }
    let result: Result<Void, any Error>
    do { result = .success(try await steps(model)) } catch { result = .failure(error) }
    reading.cancel()
    following.cancel()
    try await reading.value
    await following.value
    try FileManager.default.removeItem(at: root)
    try result.get()
  }

  func names() -> [String] {
    (try? FileManager.default.contentsOfDirectory(atPath: spool.path(percentEncoded: false))) ?? []
  }

  /// Adds the lines to the file, in one step.
  func write(_ name: String, _ lines: String...) throws {
    let file = spool.appending(path: name)
    if !FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) { try Data().write(to: file) }
    let handle = try FileHandle(forWritingTo: file)
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: Data(lines.map { $0 + "\n" }.joined().utf8))
  }

  static func name(_ instance: String, startedAt: Int64) -> String { "server-101-\(instance).\(startedAt).jsonl" }

  static func run(_ id: String) -> String { line(id, "run.started", session: #""sessionID":"ses_sample","#) }

  static func line(_ id: String, _ kind: String, session: String = "") -> String {
    #"{"v":1,"id":"\#(id)","source":"opencode.server","kind":"\#(kind)","at":1000,\#(session)"data":{}}"#
  }
}
