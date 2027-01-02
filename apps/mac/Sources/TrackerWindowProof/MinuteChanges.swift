import TrackerCore

enum MinuteChanges {
  private static let milliseconds: Int64 = 60_000

  static func most(in rows: [(at: Int64, front: WindowFront?)], from start: Int64) -> Int {
    var changes: [Int64: Int] = [:]
    var last: WindowFront?
    for row in rows {
      if let front = row.front, front != last { changes[(row.at - start) / milliseconds, default: 0] += 1 }
      last = row.front
    }
    return changes.values.max() ?? 0
  }
}
