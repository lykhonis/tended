/// The corrections of turns that count, each under the top-level session it applies to.
struct TurnCorrections {
  /// In the order in which they were created.
  private let bySession: [String: [Correction]]
  private let byTime: [Correction]

  init(_ corrections: [Correction], sessions: [SessionInfo]) {
    let topLevelIDs = Dictionary(sessions.map { ($0.id, $0.topLevelID) }, uniquingKeysWith: { $1 })
    let counted = corrections.counted
    bySession = counted.reduce(into: [:]) { bySession, correction in
      guard let sessionID = correction.sessionID else { return }
      bySession[topLevelIDs[sessionID] ?? sessionID, default: []].append(correction)
    }
    byTime = counted.filter { $0.rangeOfAnySession != nil && $0.kind == .assign }
  }

  /// The one created last among those that apply to the turn, whatever their form.
  func deciding(_ turn: Turn, topLevelID: String) -> Correction? {
    let ofSession = bySession[topLevelID]?.last { $0.covers(turn.start) }
    let ofTime = turn.opener == .owner ? byTime.last { $0.covers(turn.start) } : nil
    guard let ofSession, let ofTime else { return ofSession ?? ofTime }
    return ofSession.isCreatedBefore(ofTime) ? ofTime : ofSession
  }
}

extension [Correction] {
  /// Those that have an effect, in the order in which they were created: not taken back, and with a target.
  var counted: [Correction] {
    filter { $0.revertedAt == nil && $0.target != nil }.sorted { $0.isCreatedBefore($1) }
  }
}

extension Correction {
  /// Where it puts a turn; nil for an `assign` without a client, which the store refuses.
  var target: Target? {
    switch kind {
    case .assign: clientID.map { .client(clientID: $0, projectID: projectID) }
    case .exclude: .ignored
    }
  }

  /// nil without a time range, and with half of one.
  private var range: TimeRange? {
    guard let startAt, let endAt else { return nil }
    return TimeRange(start: startAt, end: endAt)
  }

  /// The time range of a correction that names no session; nil for every other.
  var rangeOfAnySession: TimeRange? {
    sessionID == nil ? range : nil
  }

  /// Whether its time range contains the moment; without one it covers all of time, and with half of one nothing.
  func covers(_ moment: Int64) -> Bool {
    range?.contains(moment) ?? (startAt == nil && endAt == nil)
  }

  func isCreatedBefore(_ other: Correction) -> Bool {
    (createdAt, id) < (other.createdAt, other.id)
  }
}
