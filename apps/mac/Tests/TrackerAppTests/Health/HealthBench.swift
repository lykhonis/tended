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
    ])

  struct Answers {
    var check: Result<PluginHealth, any Error> = .success(.installed)
    /// The check then ends only when it is cancelled.
    var checkNeverEnds = false
    /// The check then ends once this is false again.
    var checkIsHeld = false
    var plan: Result<InstallPlan, any Error> = .success(FakeInstaller.samplePlan)
    var install: Result<PluginHealth, any Error> = .success(.installed)
    var remove: Result<RemovalResult, any Error> = .success(RemovalResult(projectLeftInOpencode: nil))
  }

  private let answers = Mutex(Answers())
  private let made = Mutex<[Call]>([])

  var calls: [Call] { made.withLock { $0 } }

  func set(_ change: (inout sending Answers) -> Void) { answers.withLock { change(&$0) } }

  func check() async throws -> PluginHealth {
    made.withLock { $0.append(.check) }
    if answers.withLock({ $0.checkNeverEnds }) { try await Task.sleep(for: .seconds(600)) }
    while answers.withLock({ $0.checkIsHeld }) { try await Task.sleep(for: .milliseconds(5)) }
    return try answers.withLock { try $0.check.get() }
  }

  func plan() async throws -> InstallPlan {
    made.withLock { $0.append(.plan) }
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
  let queries = Mutex<[ObservationQuery]>([])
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
    return inputMinutes.withLock { $0 }.map {
      Observation(id: "input-\($0)", source: .presence, at: $0, sessionID: nil, data: .inputMinute(lastInputAt: $0))
    }
  }

  func spoolPosition(file: String) throws -> Int64? { nil }
  func spoolFiles() throws -> Set<String> { [] }
  func forgetSpoolFile(_ file: String) throws { _ = try writes.withLock { try $0.get() } }
}

extension IngestHealth {
  static func sample(
    issues: [IngestIssueReason: Int] = [:], dropped: [DropReason: Int] = [:], lastObservationAt: Int64? = nil
  ) -> IngestHealth {
    IngestHealth(
      issues: Dictionary(uniqueKeysWithValues: IngestIssueReason.allCases.map { ($0, issues[$0, default: 0]) }),
      droppedLines: Dictionary(uniqueKeysWithValues: DropReason.allCases.map { ($0, dropped[$0, default: 0]) }),
      lastObservationAt: lastObservationAt)
  }
}

@MainActor struct HealthBench {
  let installer = FakeInstaller()
  let store = FakeStore()
  let spool = SharedValue(SpoolStatus(folder: .ok, liveServerWriters: 1))
  let activity = RecordingActivity()
  let now = SharedValue(Int64(Date.now.timeIntervalSince1970 * 1000))
  let model: HealthModel

  init(
    canChangePlugin: Bool = true, locale: Locale = Locale(identifier: "en_US"),
    timeZone: TimeZone = TimeZone(secondsFromGMT: 0) ?? .current,
    preferences: any Preferences = MemoryPreferences()
  ) {
    model = HealthModel(
      store: store, installer: installer, spoolStatus: { [spool] in spool.value }, activity: activity,
      paths: AppPaths(bundleName: "Tended Dev", homeDirectory: "/Users/sample"),
      preferences: preferences, canChangePlugin: canChangePlugin, now: { [now] in now.value },
      time: LocalTime(locale: locale, timeZone: timeZone))
  }

  init(state: PluginHealth, spool status: SpoolStatus = SpoolStatus(folder: .ok, liveServerWriters: 1)) {
    self.init()
    installer.set { $0.check = .success(state) }
    spool.value = status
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

/// Waits for something another task does. Fails the test by returning when it does not come.
@MainActor func until(_ condition: @MainActor () -> Bool) async {
  for _ in 0..<500 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
}
