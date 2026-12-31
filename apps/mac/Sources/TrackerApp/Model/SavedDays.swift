import TrackerCore

struct SavedDays: Sendable {
  private let snapshots: [ReportSnapshot]

  static func load(for lines: [ReportLine], from snapshots: any SnapshotStoring) async throws -> SavedDays {
    let days = Dictionary(grouping: lines, by: \.clientID).mapValues { $0.map(\.day) }
    let found = try await Blocking.run {
      try days.flatMap { clientID, days -> [ReportSnapshot] in
        guard let start = days.min(), let end = days.max() else { return [] }
        return try snapshots.snapshots(clientID: clientID, overlapping: (start: start, end: end))
      }
    }
    return SavedDays(snapshots: found)
  }

  func contains(_ line: ReportLine) -> Bool {
    snapshots.contains { $0.clientID == line.clientID && $0.covers(line.day) }
  }
}
