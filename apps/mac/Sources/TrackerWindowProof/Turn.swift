import Synchronization

struct Turn {
  let sights: [Sight]
  let after: [Sight]
  let isInsideAReading: Bool

  var isInTime: Bool { !sights.contains(where: \.isLate) }
}

struct TurnCount {
  private var turns = 0
  private var inside = 0

  mutating func add(_ turn: Turn) {
    turns += 1
    if turn.isInsideAReading { inside += 1 }
  }

  func judge(_ finding: Finding) -> Finding {
    guard turns > 0 else { return finding }
    let count = "\(inside) of \(turns) changes fell inside a reading"
    guard finding.outcome == .passed, inside == 0 else {
      return Finding(outcome: finding.outcome, seen: finding.seen, alwaysSaid: count)
    }
    return Finding(
      outcome: .skipped, seen: finding.seen, alwaysSaid: "\(count), so what a reading does then is not known")
  }
}

final class Repeats: Sendable {
  private let left = Mutex(5)

  func useOne() -> Bool {
    left.withLock { left in
      guard left > 0 else { return false }
      left -= 1
      return true
    }
  }
}
