/// What the owner is on right now.
public enum NowState: Sendable, Equatable, Codable {
  case client(clientID: String, projectID: String?)
  case unassigned(WorkPlace)
  case idle

  /// An ignored folder counts as idle, because nobody has to assign it.
  init(attention: [AttentionSegment], now: Int64, targets: TargetMap) {
    // A segment ends before its end, so the moment just before now tells.
    guard let index = attention.lastIndex(where: { $0.range.contains(now - 1) }) else {
      self = .idle
      return
    }
    switch attention[index].target {
    case .client(let clientID, let projectID): self = .client(clientID: clientID, projectID: projectID)
    case .unassigned:
      self = .unassigned(
        UnassignedPlaces.place(at: now - 1, inSegmentAt: index, of: attention, targets: targets))
    case .ignored: self = .idle
    }
  }
}
