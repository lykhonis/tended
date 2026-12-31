import Foundation
import TrackerCore

final class FakeSnapshots: SnapshotStoring {
  struct Call: Equatable {
    let clientID: String
    let start: LocalDay
    let end: LocalDay
    let isOnMainThread: Bool
  }

  let stored: SharedValue<[ReportSnapshot]>
  let calls = SharedValue<[Call]>([])
  let isHeld = SharedValue(false)
  let failure = SharedValue<SampleError?>(nil)

  init(_ snapshots: [ReportSnapshot] = []) { stored = SharedValue(snapshots) }

  func saveSnapshot(_ snapshot: ReportSnapshot) throws { stored.update { $0.append(snapshot) } }

  func snapshots(
    clientID: String, overlapping days: (start: LocalDay, end: LocalDay)
  ) throws -> [ReportSnapshot] {
    calls.update {
      $0.append(Call(clientID: clientID, start: days.start, end: days.end, isOnMainThread: Thread.isMainThread))
    }
    hold { isHeld.value }
    if let failure = failure.value { throw failure }
    return stored.value.filter { $0.clientID == clientID && $0.startDay <= days.end && days.start <= $0.endDay }
  }
}

extension ReportSnapshot {
  init(of clientID: String, from start: LocalDay, to end: LocalDay) {
    self.init(
      id: "\(clientID) from \(start)", clientID: clientID, startDay: start, endDay: end, lines: [], createdAt: 1)
  }
}
