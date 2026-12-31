import Foundation
import Synchronization
import TrackerCore
import TrackerSetup

@testable import TrackerApp

struct SampleError: Error, LocalizedError, Equatable {
  let errorDescription: String?

  init(_ description: String) { errorDescription = description }
}

final class FakeInstaller: PluginInstalling {
  enum Call: Equatable {
    case check, plan, folder
    case install(InstallPlan)
    case remove
  }

  static let samplePlan = InstallPlan(
    pluginFolder: "/config/plugins/tended-dev",
    paths: [
      "/config/plugins", "/config/plugins/tended-dev", "/config/plugins/tended-dev/install.json",
      "/config/plugins/tended-dev/src", "/config/plugins/tended-dev/src/index.ts",
    ], replacesPlugin: false)

  struct Answers {
    var check: Result<PluginHealth, any Error> = .success(.installed)
    /// What a look at the folder gives. `nil` when it is the same as the check would find.
    var look: Result<PluginHealth?, any Error>?
    /// The check then ends only when it is cancelled.
    var checkNeverEnds = false
    /// The check then ends once this is false again.
    var checkIsHeld = false
    var planIsHeld = false
    var plan: Result<InstallPlan, any Error> = .success(FakeInstaller.samplePlan)
    var install: Result<PluginHealth, any Error> = .success(.installed)
    var remove: Result<RemovalResult, any Error> = .success(
      RemovalResult(projectLeftInOpencode: nil, pluginRemoved: true, skillRemoved: false))
  }

  private let answers = Mutex(Answers())
  private let made = Mutex<[Call]>([])
  /// How often the folder was looked at.
  let looks = SharedValue(0)

  var calls: [Call] { made.withLock { $0 } }

  func set(_ change: (inout sending Answers) -> Void) { answers.withLock { change(&$0) } }

  func check() async throws -> PluginHealth {
    made.withLock { $0.append(.check) }
    if answers.withLock({ $0.checkNeverEnds }) { try await Task.sleep(for: .seconds(600)) }
    while answers.withLock({ $0.checkIsHeld }) { try await Task.sleep(for: .milliseconds(5)) }
    return try answers.withLock { try $0.check.get() }
  }

  func folderProblem() async throws -> PluginHealth? {
    looks.update { $0 += 1 }
    return try answers.withLock { try $0.look?.get() ?? (try? $0.check.get())?.folderProblem }
  }

  func plan() async throws -> InstallPlan {
    made.withLock { $0.append(.plan) }
    while answers.withLock({ $0.planIsHeld }) { try await Task.sleep(for: .milliseconds(5)) }
    return try answers.withLock { try $0.plan.get() }
  }

  func folder() async throws -> String {
    made.withLock { $0.append(.folder) }
    return Self.samplePlan.pluginFolder
  }

  func install(_ plan: InstallPlan) async throws {
    made.withLock { $0.append(.install(plan)) }
    try answers.withLock { $0.check = .success(try $0.install.get()) }
  }

  func remove() async throws -> RemovalResult {
    made.withLock { $0.append(.remove) }
    return try answers.withLock {
      let result = try $0.remove.get()
      $0.check = .success(.notInstalled)
      return result
    }
  }
}

final class FakeStore: ObservationStoring {
  let health = Mutex<Result<IngestHealth, SampleError>>(.success(.sample()))
  let inputMinutes = Mutex<[Int64]>([])
  let recorded = Mutex<[Observation]>([])
  let queries = Mutex<[ObservationQuery]>([])
  let runReadsAreHeld = SharedValue(false)
  let writes = Mutex<Result<Int, SampleError>>(.success(1))
  /// Runs once, between a read of the health and its answer.
  let slowRead = Mutex<(@Sendable () -> Void)?>(nil)

  func ingestHealth() throws -> IngestHealth {
    let found = health.withLock { $0 }
    let wait = slowRead.withLock { slow in
      defer { slow = nil }
      return slow
    }
    wait?()
    return try found.get()
  }
  func store(_ batch: SpoolBatch) throws -> Int { try writes.withLock { try $0.get() } }
  func insert(_ observations: [Observation], receivedAt: Int64) throws -> Int { try writes.withLock { try $0.get() } }
  func observations(_ query: ObservationQuery) throws -> [Observation] {
    queries.withLock { $0.append(query) }
    if query.kinds?.contains(ObservationKind.runStarted.rawValue) ?? true {
      while runReadsAreHeld.value { Thread.sleep(forTimeInterval: 0.005) }
    }
    let minutes = inputMinutes.withLock { $0 }.map {
      Observation(id: "input-\($0)", source: .presence, at: $0, sessionID: nil, data: .inputMinute(lastInputAt: $0))
    }
    return minutes + recorded.withLock { $0.filter { query.kinds?.contains($0.data.kind.rawValue) ?? true } }
  }

  func spoolPosition(file: String) throws -> Int64? { nil }
  func spoolFiles() throws -> Set<String> { [] }
  func forgetSpoolFile(_ file: String) throws { _ = try writes.withLock { try $0.get() } }
}

extension IngestHealth {
  static func sample(
    issues: [IngestIssueReason: Int] = [:], dropped: [DropReason: Int] = [:], lastActivityAt: Int64? = nil
  ) -> IngestHealth {
    IngestHealth(
      issues: Dictionary(uniqueKeysWithValues: IngestIssueReason.allCases.map { ($0, issues[$0, default: 0]) }),
      droppedLines: Dictionary(uniqueKeysWithValues: DropReason.allCases.map { ($0, dropped[$0, default: 0]) }),
      lastActivityAt: lastActivityAt)
  }
}

@MainActor struct HealthBench {
  let installer = FakeInstaller()
  let store = FakeStore()
  let spool = SharedValue(SpoolStatus(folder: .ok, liveServerWriters: 1))
  /// The opencode that runs in the background.
  let opencode = SharedValue<Result<Int32?, SampleError>>(.success(100))
  let looks = Looks()
  let activity = RecordingActivity()
  let now = SharedValue(Int64(Date.now.timeIntervalSince1970 * 1000))
  let model: HealthModel

  init(
    canChangePlugin: Bool = true, locale: Locale = Locale(identifier: "en_US"),
    timeZone: TimeZone = TimeZone(secondsFromGMT: 0) ?? .current,
    preferences: any Preferences = MemoryPreferences(), installing: (any PluginInstalling)? = nil,
    paths: AppPaths = AppPaths(bundleName: "Tended Dev", homeDirectory: "/Users/sample")
  ) {
    model = HealthModel(
      store: store, installer: installing ?? installer, spoolStatus: { [spool] in spool.value },
      opencodeProcess: { [opencode] in try opencode.value.get() }, untilNextLook: looks.next, activity: activity,
      paths: paths,
      preferences: preferences, canChangePlugin: canChangePlugin, now: { [now] in now.value },
      time: LocalTime(locale: locale, timeZone: timeZone))
  }

  func whileFollowing(_ steps: () async -> Void) async {
    let following = Task { [model] in await model.follow() }
    await steps()
    following.cancel()
    await following.value
  }

  /// Lets a minute pass with a look at opencode, and returns when a check that follows from it is over.
  func minute() async {
    now.value += 60_000
    await looks.again()
    await until { !model.isChecking }
  }

  init(state: PluginHealth, spool status: SpoolStatus = SpoolStatus(folder: .ok, liveServerWriters: 1)) {
    self.init()
    installer.set { $0.check = .success(state) }
    spool.value = status
  }
}

/// Lets a model look at opencode again when the test wants it.
final class Looks: Sendable {
  private let waits = SharedValue(0)
  private let (looks, look) = AsyncStream.makeStream(of: Void.self)

  func next() async throws {
    waits.update { $0 += 1 }
    for await _ in looks { return }
    throw CancellationError()
  }

  /// Returns when the look is over and a check that follows from it has begun.
  @MainActor func again() async {
    await until { waits.value > 0 }
    let before = waits.value
    look.yield()
    await until { waits.value > before }
  }
}

final class SharedValue<Value: Sendable>: Sendable {
  private let held: Mutex<Value>

  init(_ value: Value) { held = Mutex(value) }

  var value: Value {
    get { held.withLock { $0 } }
    set { held.withLock { $0 = newValue } }
  }

  func update(_ change: (inout sending Value) -> Void) { held.withLock { change(&$0) } }
}

/// Waits for something another task does, long enough for a busy computer. When it does not come this returns, and what
/// the test expects next fails.
@MainActor func until(_ condition: @MainActor () -> Bool) async {
  for _ in 0..<3000 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
}
