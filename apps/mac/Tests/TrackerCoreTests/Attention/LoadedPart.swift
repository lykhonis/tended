import TrackerCore

/// The observations that are loaded to calculate a part of the days: those around it, everything of the sessions that
/// matter in it, and what tells the state at its start.
struct LoadedPart {
  let observations: [Observation]

  init(_ day: AttentionDay, _ part: TimeRange) {
    let settings = ["2026-01-06", "2026-01-07"].map { day.config.settings.value(on: $0) }
    let waits = ["2026-01-06", "2026-01-07"].flatMap { date in
      ["client-a", "client-b"].map { client in
        day.config.terms.value(clientID: client, on: date, settings: day.config.settings.value(on: date))
          .attendedWaitLimitSeconds
      }
    }
    let idle = settings.map(\.idleAfterSeconds).max() ?? 0
    let wait = (waits + settings.map(\.attendedWaitLimitSeconds)).max() ?? 0
    let reading = settings.map(\.readingLimitSeconds).max() ?? 0
    // An input is recorded under the start of its minute, up to a minute before it.
    let margin = Int64(max(reading, SignOfLife.timeoutSeconds, wait + idle) + 60) * 1000
    let window = TimeRange(start: part.start - margin, end: part.end + margin)

    let ordered = day.observations.sorted { ($0.at, $0.id) < ($1.at, $1.id) }
    let before = ordered.filter { $0.at < window.start }
    let inside = ordered.filter { window.start <= $0.at && $0.at < window.end }
    let after = ordered.filter { window.end <= $0.at }
    let upToEnd = before + inside

    let topLevelIDs = Dictionary(day.sessions.map { ($0.id, $0.topLevelID) }, uniquingKeysWith: { $1 })
    let running = topLevelIDs.keys.filter { id in
      let edges = before.filter { $0.sessionID == id && ($0.data == .runStarted || $0.data.kind == .runEnded) }
      return edges.last?.data == .runStarted
    }
    let involved = Set((inside.compactMap(\.sessionID) + running).compactMap { topLevelIDs[$0] })
    let isInvolved = { (observation: Observation) in
      observation.sessionID.flatMap { topLevelIDs[$0] }.map(involved.contains) ?? false
    }
    let families = ordered.filter { isInvolved($0) && ($0.data.kind == .sessionSeen || $0.at < window.start) }
    // The first turn of a session starts when it was first seen, which can be after the part.
    let firstSeen = topLevelIDs.keys.compactMap { id in ordered.first { $0.sessionID == id } }.filter(isInvolved)

    let closing = topLevelIDs.keys.flatMap { id -> [Observation] in
      let later = after.filter { $0.sessionID == id }
      let runEdge = later.firstIndex { $0.data == .runStarted || $0.data.kind == .runEnded }
      let signs = later[...(runEdge ?? later.endIndex - 1)].filter { $0.data == .runAlive || $0.data == .runStarted }
      let answers = later.filter { $0.data.kind == .ownerAnswered }
      return signs + answers + (runEdge.map { [later[$0]] } ?? [])
    }
    .filter(isInvolved)
    let presence = after.filter { $0.source == .presence }
    let wake = presence.firstIndex { $0.data == .systemWoke || $0.data == .systemSlept } ?? presence.endIndex - 1

    // The unlock of a lock that is on at the end of what is loaded.
    let screen = { (observation: Observation) in
      observation.data == .screenLocked || observation.data == .screenUnlocked
    }
    let unlock = upToEnd.last(where: screen)?.data == .screenLocked ? after.first(where: screen) : nil

    let states: Set<ObservationKind> = [.pinStarted, .pinEnded, .screenLocked, .systemSlept, .systemWoke]
    let earliest = families.first { $0.at < window.start }?.at ?? window.start
    let changes = before.filter { states.contains($0.data.kind) && earliest <= $0.at }
    let latest = states.union([.screenUnlocked, .pauseStarted, .pauseEnded]).compactMap { kind in
      before.last { $0.data.kind == kind }
    }
    // What was already on at the earliest observation loaded, and can have ended before the part.
    let atEarliest = states.compactMap { kind in before.last { $0.data.kind == kind && $0.at < earliest } }
    // What ends a sleep whose wake was lost.
    let presenceBefore = before.filter { $0.source == .presence }
    let afterSleeps = zip(presenceBefore, presenceBefore.dropFirst()).filter { $0.0.data == .systemSlept }.map(\.1)
    let terminals = ["win-1", "win-2", "win-3"].flatMap { window -> [Observation] in
      let statements = before.filter { $0.instanceID == window }
      return [statements.last, statements.last { $0.data.kind == .viewChanged }].compactMap(\.self)
    }
    let zones = ordered.filter { $0.data.kind == .timezoneChanged }

    let loaded =
      inside + families + closing + presence.prefix(wake + 1) + changes + latest + atEarliest + afterSleeps + terminals
      + zones + [unlock].compactMap(\.self) + firstSeen
    let ids = Set(loaded.map(\.id))
    observations = upToEnd.filter { ids.contains($0.id) } + after.filter { ids.contains($0.id) }
  }
}

extension Observation {
  fileprivate var instanceID: String? {
    switch data {
    case .viewChanged(let instanceID, _), .viewAlive(let instanceID), .viewClosed(let instanceID): instanceID
    default: nil
    }
  }
}
