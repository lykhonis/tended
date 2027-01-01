import TrackerCore

struct DaySelection: Equatable {
  var row: DayRow
  var range: TimeRange?

  var scope: Actions.Scope? {
    switch (row.sessionID, range) {
    case (let sessionID?, let range?): .sessionDuring(sessionID, range)
    case (let sessionID?, nil): .session(sessionID)
    case (nil, let range?): .time(range)
    case (nil, nil): nil
    }
  }

  func range(on row: DayRow) -> TimeRange? {
    let isOfTimeline = self.row.sessionID == nil && row.sessionID == nil
    return isOfTimeline || self.row == row ? range : nil
  }

  var timeOfTheOwner: TimeRange? { row.sessionID == nil ? range : nil }
}

enum DayKey: CaseIterable {
  case up, down, left, right, extendLeft, extendRight, choose, exclude, escape

  var repeatsWhileHeld: Bool {
    switch self {
    case .up, .down, .left, .right, .extendLeft, .extendRight: true
    case .choose, .exclude, .escape: false
    }
  }
}

extension TimeRange {
  func moved(by step: Int64, within day: TimeRange) -> TimeRange {
    let step = min(max(step, day.start - start), day.end - end)
    return TimeRange(start: start + step, end: end + step)
  }

  func extended(by step: Int64, atLeast shortest: Int64, within day: TimeRange) -> TimeRange {
    TimeRange(start: start, end: min(max(end + step, start + shortest), day.end))
  }
}
