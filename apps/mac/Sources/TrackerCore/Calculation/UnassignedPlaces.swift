struct UnassignedPlaces {
  private struct Bucket {
    struct Family {
      var own: [TimeRange] = []
      var agent: [TimeRange] = []
    }

    var own: [TimeRange] = []
    var agent: [TimeRange] = []
    var families: [String: Family] = [:]

    mutating func addOwn(_ range: TimeRange, family: String?) {
      own.append(range)
      if let family { families[family, default: Family()].own.append(range) }
    }

    mutating func addAgent(_ range: TimeRange, family: String) {
      agent.append(range)
      families[family, default: Family()].agent.append(range)
    }
  }

  private var buckets: [WorkPlace: Bucket] = [:]

  // A wait takes its place from the attention before it, so all of the attention is given, not what is in the range.
  init(
    attention: [AttentionSegment], agentRuns: [AgentRun], sessions: [SessionInfo], targets: TargetMap, range: TimeRange
  ) {
    let topLevelIDs = sessions.topLevelIDs
    var placing = Placing(targets: targets)
    var earlier: AttentionSegment?
    for segment in attention {
      defer { if segment.reason.canBeFollowedByAWait { earlier = segment } }
      guard segment.isWithoutClient, segment.range.intersection(range) != nil else { continue }
      let parts =
        segment.reason == .attendedWait
        ? placing.waitParts(of: segment, after: earlier) : placing.parts(of: segment)
      let family = segment.sessionID.map { topLevelIDs[$0] ?? $0 }
      for part in parts {
        guard let cut = part.range.intersection(range) else { continue }
        buckets[part.place, default: Bucket()].addOwn(cut, family: family)
      }
    }
    for run in agentRuns where run.isWithoutClient {
      guard let cut = run.range.intersection(range) else { continue }
      let place = placing.place(sessionID: run.sessionID, at: run.range.start)
      buckets[place, default: Bucket()].addAgent(cut, family: topLevelIDs[run.sessionID] ?? run.sessionID)
    }
  }

  func days(zones: ZoneHistory) -> [PlaceDay] {
    var lookup = LocalDayLookup(zones: zones)
    let places = buckets.flatMap { place, bucket in Self.places(of: place, bucket, days: &lookup) }
    return Dictionary(grouping: places, by: \.day).sorted { $0.key < $1.key }.map { day, places in
      PlaceDay(day: day, places: Self.ordered(places.map(\.place)))
    }
  }

  static func place(at moment: Int64, inSegmentAt index: Int, of attention: [AttentionSegment], targets: TargetMap)
    -> WorkPlace
  {
    let placing = Placing(targets: targets)
    let segment = attention[index]
    guard segment.reason == .attendedWait,
      let earlier = attention[..<index].last(where: { $0.reason.canBeFollowedByAWait })
    else { return placing.place(of: segment, at: moment) }
    return placing.place(of: earlier, at: earlier.range.end - 1)
  }

  static func ordered(_ places: [UnassignedPlace]) -> [UnassignedPlace] {
    places.sorted { $0.sortKey < $1.sortKey }
  }

  private struct DayPlace {
    let day: LocalDay
    let place: UnassignedPlace
  }

  private static func places(of place: WorkPlace, _ bucket: Bucket, days: inout LocalDayLookup) -> [DayPlace] {
    let whole = UnassignedTime.byDay(own: bucket.own, agent: bucket.agent, days: &days)
    let families = bucket.families.map { family, ranges in
      (family, UnassignedTime.byDay(own: ranges.own, agent: ranges.agent, days: &days))
    }
    return whole.map { day, time in
      let sessions = families.compactMap { family, byDay in
        byDay[day].map { PlaceSession(sessionID: family, time: $0.time, attention: $0.own, agent: $0.agent) }
      }.sorted { $0.sortKey < $1.sortKey }
      let placed = UnassignedPlace(
        place: place, time: time.time, attention: time.own, agent: time.agent, sessions: sessions)
      return DayPlace(day: day, place: placed)
    }
  }
}

private struct Placing {
  struct Part {
    let range: TimeRange
    let place: WorkPlace
  }

  let targets: TargetMap
  private var boundaries: [String: [Int64]] = [:]

  init(targets: TargetMap) {
    self.targets = targets
  }

  func place(sessionID: String, at moment: Int64) -> WorkPlace {
    WorkPlace(
      folder: targets.folder(sessionID: sessionID, at: moment),
      decision: targets.decision(sessionID: sessionID, at: moment))
  }

  func place(of segment: AttentionSegment, at moment: Int64) -> WorkPlace {
    segment.sessionID.map { place(sessionID: $0, at: moment) } ?? .otherApps
  }

  mutating func parts(of segment: AttentionSegment) -> [Part] {
    guard let sessionID = segment.sessionID else { return [Part(range: segment.range, place: .otherApps)] }
    let cuts = boundaries(of: sessionID)
    return segment.range.split(at: cuts).map { Part(range: $0, place: place(sessionID: sessionID, at: $0.start)) }
  }

  mutating func waitParts(of wait: AttentionSegment, after earlier: AttentionSegment?) -> [Part] {
    guard let earlier else { return parts(of: wait) }
    return [Part(range: wait.range, place: place(of: earlier, at: earlier.range.end - 1))]
  }

  private mutating func boundaries(of sessionID: String) -> [Int64] {
    if let known = boundaries[sessionID] { return known }
    let made = targets.turnBoundaries(topLevelID: sessionID)
    boundaries[sessionID] = made
    return made
  }
}

extension UnassignedPlace {
  fileprivate var sortKey: (Int, Int, Int, String) {
    (place.rank, -time.larger, -time.smaller, place.path)
  }
}

extension PlaceSession {
  fileprivate var sortKey: (Int, Int, String) { (-time.larger, -time.smaller, sessionID) }
}

extension UnassignedTime {
  fileprivate var larger: Int { max(attentionSeconds, agentSeconds) }
  fileprivate var smaller: Int { min(attentionSeconds, agentSeconds) }
}

extension WorkPlace {
  fileprivate var rank: Int {
    switch self {
    case .sharedFolder: 0
    case .folder: 1
    case .noFolder: 2
    case .otherApps: 3
    }
  }

  fileprivate var path: String {
    switch self {
    case .sharedFolder(let path), .folder(let path): path
    case .noFolder, .otherApps: ""
    }
  }
}
