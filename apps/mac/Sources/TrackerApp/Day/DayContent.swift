import TrackerCore

struct SessionLane: Equatable, Sendable, Identifiable {
  let id: String
  let title: String
  let time: UnassignedTime?
  let own: [TimeRange]
  let agents: [TimeRange]
}

struct LaneGroup: Equatable, Sendable, Identifiable {
  enum Owner: Hashable, Sendable {
    case client(String)
    case place(WorkPlace)
  }

  let owner: Owner
  let name: String
  var isShared = false
  var time: UnassignedTime?
  let own: [TimeRange]
  let agents: [TimeRange]?
  let sessions: [SessionLane]
  var target: AssignTarget?
  var projects: [AssignTarget] = []

  var id: Owner { owner }
}

struct DayRow: Hashable, Sendable {
  let owner: LaneGroup.Owner
  var sessionID: String?
}

struct DayContent: Equatable, Sendable {
  let range: TimeRange
  let clients: [LaneGroup]
  let places: [LaneGroup]
  let targets: [AssignTarget]
  let hasClients: Bool

  init(day: LocalDay, range: TimeRange, result: CalculationResult, document: ConfigDocument) {
    let work = SessionWork(result)
    self.range = range
    clients = work.clients(of: document)
    places = work.places(result.places.first { $0.day == day }?.places ?? [])
    targets = document.clients.flatMap(AssignTarget.all)
    hasClients = document.hasClients
  }

  var rows: [DayRow] {
    (clients + places).flatMap { group in
      [DayRow(owner: group.owner)] + group.sessions.map { DayRow(owner: group.owner, sessionID: $0.id) }
    }
  }

  func holds(_ scope: Actions.Scope) -> Bool {
    switch scope {
    case .session(let id): holds(sessionID: id)
    case .time(let range): holds(range)
    case .sessionDuring(let id, let range): holds(sessionID: id) && holds(range)
    }
  }

  private func holds(sessionID: String) -> Bool { rows.contains { $0.sessionID == sessionID } }

  private func holds(_ part: TimeRange) -> Bool { range.start <= part.start && part.end <= range.end }

  func firstTime(of row: DayRow) -> TimeRange? {
    guard let group = (clients + places).first(where: { $0.owner == row.owner }) else { return nil }
    let session = row.sessionID.flatMap { id in group.sessions.first { $0.id == id } }
    return (session.map { $0.own + $0.agents } ?? group.own + (group.agents ?? [])).united().first
  }
}

private struct SessionWork {
  private struct Piece {
    let sessionID: String?
    let target: Target
    let range: TimeRange
  }

  private let sessions: [String: SessionInfo]
  private let own: [Piece]
  private let agents: [Piece]

  init(_ result: CalculationResult) {
    let sessions = result.sessions.byID
    let topLevelID = { (id: String) in sessions[id]?.topLevelID ?? id }
    self.sessions = sessions
    own = result.attention.map {
      Piece(sessionID: $0.sessionID.map(topLevelID), target: $0.target, range: $0.range)
    }
    agents = result.agentRuns.map {
      Piece(sessionID: topLevelID($0.sessionID), target: $0.target, range: $0.range)
    }
  }

  func clients(of document: ConfigDocument) -> [LaneGroup] {
    document.clients.compactMap { client in
      let isOfClient = { (piece: Piece) in piece.target.clientID == client.id }
      let (own, agents) = (own.filter(isOfClient), agents.filter(isOfClient))
      if client.archived, own.isEmpty, agents.isEmpty { return nil }
      let targets = AssignTarget.all(of: client)
      let sessionIDs = (own + agents).sorted { $0.range.start < $1.range.start }.compactMap(\.sessionID)
      return LaneGroup(
        owner: .client(client.id), name: client.name, own: own.map(\.range), agents: agents.map(\.range),
        sessions: sessionIDs.withoutRepeats.map { id in
          SessionLane(
            id: id, title: title(of: id), time: nil, own: own.filter { $0.sessionID == id }.map(\.range),
            agents: agents.filter { $0.sessionID == id }.map(\.range))
        },
        target: targets.first, projects: Array(targets.dropFirst()))
    }
  }

  func places(_ places: [UnassignedPlace]) -> [LaneGroup] {
    let names = PlaceWords.names(of: places.map(\.place))
    return places.map { place in
      LaneGroup(
        owner: .place(place.place), name: names[place.place] ?? "", isShared: PlaceWords.isShared(place.place),
        time: place.time, own: place.attention, agents: place.place == .otherApps ? nil : place.agent,
        sessions: place.sessions.map {
          SessionLane(
            id: $0.sessionID, title: title(of: $0.sessionID), time: $0.time, own: $0.attention, agents: $0.agent)
        })
    }
  }

  private func title(of sessionID: String) -> String { SessionItem.title(sessions[sessionID]?.title) }
}

extension Target {
  fileprivate var clientID: String? {
    if case .client(let id, _) = self { id } else { nil }
  }
}
