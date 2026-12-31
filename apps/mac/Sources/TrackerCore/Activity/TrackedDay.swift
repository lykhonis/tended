public struct TrackedDay: Sendable, Equatable {
  public static let kinds: Set<ObservationKind> = LiveSession.kinds.union([.inputMinute, .resultViewed])

  public struct Session: Sendable, Equatable, Identifiable {
    public let live: LiveSession
    public let activity: DayActivity

    public var id: String { live.id }
  }

  public let range: TimeRange
  public let own: DayActivity
  public let sessions: [Session]
  public let agentMinutes: [Int]
  public let agentMilliseconds: Int64
  public let firstAt: Int64?
  public let lastAt: Int64?

  public var workingSessions: Int { sessions.filter { $0.activity.total > 0 }.count }

  public var runningSessions: Int {
    sessions.filter {
      if case .running = $0.live.state { true } else { false }
    }.count
  }

  public var waitsForOwner: Bool {
    sessions.contains {
      if case .waiting = $0.live.state { true } else { false }
    }
  }

  public func isSameDay(at moment: Int64) -> Bool { range.contains(moment) }
}

extension ActivityDay {
  public func tracked(
    observations: [Observation], imports: [ImportRecord], eventLimit: Int, now: Int64
  ) -> TrackedDay {
    let effective = Facts.effective(observations: observations, imports: imports)
    let sessions = LiveSession.all(observations: effective, eventLimit: eventLimit, now: now).map {
      TrackedDay.Session(live: $0, activity: activity(during: $0.seenWork))
    }
    let own = activity(inputMinutes: ownerMoments(in: effective, now: now))
    let activities = [own] + sessions.map(\.activity)
    return TrackedDay(
      range: range, own: own, sessions: sessions,
      agentMinutes: (0..<Self.halfHours).map { index in sessions.reduce(0) { $0 + $1.activity.minutes[index] } },
      agentMilliseconds: sessions.reduce(0) { total, session in
        total + session.live.seenWork.compactMap { $0.intersection(range) }.totalMilliseconds
      },
      firstAt: activities.compactMap(\.firstAt).min(), lastAt: activities.compactMap(\.lastAt).max())
  }

  private func ownerMoments(in observations: [Observation], now: Int64) -> [Int64] {
    let topLevelIDs = Facts.sessions(observations: observations).topLevelIDs
    return observations.filter { observation in
      guard observation.at <= now else { return false }
      if case .inputMinute = observation.data { return true }
      return observation.ownerActionSessionID(topLevelIDs: topLevelIDs) != nil
    }.map(\.at)
  }
}
