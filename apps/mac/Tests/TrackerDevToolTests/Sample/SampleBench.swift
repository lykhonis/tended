import Foundation
import Synchronization
import TrackerCore
import TrackerStore
import TrackerTestSupport

@testable import TrackerDevTool

/// The command on a temporary folder that stands for the separate opencode.
struct SampleBench {
  struct Start: Equatable {
    let command: [String]
    let environment: [String: String]
  }

  static let timeZone = "Europe/Berlin"
  /// 14:20 and some seconds in Berlin.
  static let now = milliseconds("2026-01-14T13:20:25Z")

  let sandbox: TemporaryFolder

  init() throws {
    sandbox = try TemporaryFolder(prefix: "tracker-dev-tool")
  }

  static func milliseconds(_ time: String) -> Int64 {
    guard let date = try? Date(time, strategy: .iso8601) else { preconditionFailure("not a time: \(time)") }
    return Int64(date.timeIntervalSince1970) * 1000
  }

  var environment: [String: String] { ["TRACKER_SANDBOX": sandbox.path, "PATH": "/usr/bin"] }
  var database: String { "\(sandbox.path)/app-support/tracker.sqlite" }
  var configuration: String { "\(sandbox.path)/app-config/config.yaml" }

  /// With what was started.
  @discardableResult
  func run(
    _ arguments: [String] = ["--then", "open-app", "--then", "debug"], environment: [String: String]? = nil,
    now: Int64 = now, status: Int32 = 0
  ) -> (result: CommandResult, starts: [Start]) {
    let starts = Mutex<[Start]>([])
    let result = SampleData.run(
      arguments, environment: environment ?? self.environment, now: now, timeZone: Self.timeZone
    ) { command, environment in
      starts.withLock { $0.append(Start(command: command, environment: environment)) }
      return status
    }
    return (result, starts.withLock(\.self))
  }

  /// The seven days that end today, from what is stored.
  func calculate(now: Int64 = now) throws -> CalculationResult {
    let zones = ZoneHistory(changes: [ZoneChange(at: 0, identifier: Self.timeZone)])
    let days = SampleDays.days(endingAt: now, timeZone: Self.timeZone)
    guard let start = days.first.flatMap({ zones.range(of: $0).first?.start }),
      let end = days.last.flatMap({ zones.range(of: $0).last?.end })
    else { throw NoSuchDays() }
    return Calculation.run(
      try CalculationLoader(database: TrackerDatabase(path: database))
        .calculationInput(range: TimeRange(start: start, end: end), now: now, config: nil))
  }

  struct Stored: Equatable {
    let observations: [Observation]
    /// With the running times, the corrections and every version of the configuration.
    let input: CalculationInput
  }

  func stored() throws -> Stored {
    let database = try TrackerDatabase(path: database)
    return Stored(
      observations: try ObservationStore(database: database).observations(ObservationQuery()),
      input: try CalculationLoader(database: database)
        .calculationInput(range: TimeRange(start: 0, end: Self.now + 86_400_000), now: Self.now, config: nil))
  }
}
