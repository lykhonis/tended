import Foundation
import TrackerCore

/// A stretch on a client's clock without its evidence.
struct ClockRow: Equatable, CustomStringConvertible {
  let range: TimeRange
  let clientID: String
  let category: ClockCategory
  let projectIDs: [String?]

  init(
    _ start: Moment, _ end: Moment, _ category: ClockCategory, _ clientID: String = "client-a",
    projects: [String?] = [nil]
  ) {
    range = stretch(start, end)
    self.clientID = clientID
    self.category = category
    projectIDs = projects
  }

  init(_ segment: ClockSegment) {
    range = segment.range
    clientID = segment.clientID
    category = segment.category
    projectIDs = segment.projectShares.map(\.projectID)
  }

  var description: String {
    "\(Moment(milliseconds: range.start).clock)-\(Moment(milliseconds: range.end).clock) \(category) \(clientID) "
      + projectIDs.map { $0 ?? "-" }.joined(separator: "+")
  }
}

extension Moment {
  var clock: String {
    let seconds = milliseconds / 1000 % 86_400
    return "\(seconds / 3600):\(seconds / 60 % 60):\(seconds % 60)"
  }
}

enum SampleClock {
  static func build(
    _ attention: [AttentionSegment], _ runs: [AgentRun], _ clients: [ConfigClient] = [],
    zones: ZoneHistory = ZoneHistory(changes: [])
  ) -> [ClockSegment] {
    let config = ConfigHistory(versions: [version(1, document(clients), from: "2026-01-01")])
    return BillableClock.build(
      attention: attention, agentRuns: runs, settings: config.settings, terms: config.terms, zones: zones)
  }

  static func on(_ clientID: String = "client-a", _ projectID: String? = nil) -> Target {
    .client(clientID: clientID, projectID: projectID)
  }

  static func attended(
    _ start: Moment, _ end: Moment, _ target: Target = on(), kind: AttentionKind = .active,
    session: String? = "ses-a", basis: Basis = .observed, evidence: [String] = ["input"]
  ) -> AttentionSegment {
    AttentionSegment(
      range: stretch(start, end), kind: kind, sessionID: session, target: target, basis: basis,
      reason: kind == .elsewhere ? .elsewhere : .sessionInFront, evidence: evidence)
  }

  static func ran(
    _ start: Moment, _ end: Moment, _ target: Target = on(), session: String = "ses-a", automation: Bool = false,
    evidence: [String] = ["run"]
  ) -> AgentRun {
    AgentRun(
      sessionID: session, range: stretch(start, end), target: target, automation: automation, evidence: evidence)
  }
}
