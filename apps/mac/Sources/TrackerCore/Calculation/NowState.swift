/// What the owner is on right now.
public enum NowState: Sendable, Equatable, Codable {
  case client(clientID: String, projectID: String?)
  case unassigned, idle, paused

  /// `attention` is that up to `now`. An ignored folder counts as idle, because nobody has to assign it.
  init(attention: [AttentionSegment], isPaused: Bool, now: Int64) {
    if isPaused {
      self = .paused
      return
    }
    // A segment ends before its end, so the moment just before now tells.
    switch attention.last(where: { $0.range.contains(now - 1) })?.target {
    case .client(let clientID, let projectID): self = .client(clientID: clientID, projectID: projectID)
    case .unassigned: self = .unassigned
    case .ignored, nil: self = .idle
    }
  }
}
