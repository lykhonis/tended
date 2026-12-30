import Foundation
import Synchronization
import TrackerCore
import TrackerTestSupport

/// Gives the same facts for every range, and tells which ranges were asked for.
final class MemoryCalculation: CalculationLoading {
  private let input: CalculationInput
  private let asked = Mutex<[TimeRange]>([])

  init(_ input: CalculationInput) {
    self.input = input
  }

  convenience init(day: String) throws {
    let data = try Data(contentsOf: Fixtures.url("days/\(day).json"))
    self.init(try JSONDecoder().decode(CalculationInput.self, from: data))
  }

  var now: Int64 { input.now }
  var fixtureRange: TimeRange { input.range }
  var ranges: [TimeRange] { asked.withLock { $0 } }
  var changes: AsyncStream<Void> { AsyncStream { $0.finish() } }

  func calculationInput(range: TimeRange, now: Int64, config: ConfigHistory?) -> CalculationInput {
    asked.withLock { $0.append(range) }
    return CalculationInput(
      observations: input.observations, imports: input.imports, appRuns: input.appRuns,
      corrections: input.corrections, config: config ?? input.config, range: range, now: now)
  }
}

final class MemorySnapshots: SnapshotStoring {
  struct Full: Error {}

  private let stored: Mutex<[ReportSnapshot]>
  private let isFull: Bool

  init(_ stored: [ReportSnapshot] = [], isFull: Bool = false) {
    self.stored = Mutex(stored)
    self.isFull = isFull
  }

  var all: [ReportSnapshot] { stored.withLock { $0 } }

  func saveSnapshot(clientID: String, startDay: LocalDay, endDay: LocalDay, lines: [ReportLine], at: Int64) throws {
    guard !isFull else { throw Full() }
    stored.withLock {
      $0.append(
        ReportSnapshot(
          id: "snapshot-\($0.count + 1)", clientID: clientID, startDay: startDay, endDay: endDay, lines: lines,
          createdAt: at))
    }
  }

  func snapshots(clientID: String, overlapping days: (start: LocalDay, end: LocalDay)) -> [ReportSnapshot] {
    all.filter { $0.clientID == clientID && $0.startDay <= days.end && $0.endDay >= days.start }
  }
}
