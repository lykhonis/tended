import TrackerCore

extension LocalTime {
  func span(_ range: TimeRange) -> String { "\(time(range.start)) – \(time(range.end))" }
}

extension DayUndo {
  func title(_ time: LocalTime) -> String {
    switch self {
    case .session(let asked): "Undo assignment of \(SessionItem.title(asked.sessionTitle))"
    case .range(let correction): "Undo \(correction.kind.noun) \(correction.range.map(time.span) ?? "")"
    }
  }
}

extension CorrectionKind {
  fileprivate var noun: String {
    switch self {
    case .assign: "assignment"
    case .exclude: "exclusion"
    }
  }
}
