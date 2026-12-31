import Foundation
import TrackerCore

struct Actions: Sendable {
  enum Scope {
    case session(String)
    case time(TimeRange)
    case sessionDuring(String, TimeRange)
  }

  private let corrections: any CorrectionStoring
  private let observations: any ObservationStoring
  private let now: @Sendable () -> Int64

  init(
    corrections: any CorrectionStoring, observations: any ObservationStoring, now: @escaping @Sendable () -> Int64
  ) {
    self.corrections = corrections
    self.observations = observations
    self.now = now
  }

  func assignment(of shown: FrontSession, to clientID: String, projectID: String? = nil) -> Correction {
    assignment(of: .session(shown.sessionID), to: clientID, projectID: projectID)
  }

  func assignment(of scope: Scope, to clientID: String, projectID: String? = nil) -> Correction {
    correction(.assign, of: scope, clientID: clientID, projectID: projectID)
  }

  func exclusion(of scope: Scope) -> Correction {
    correction(.exclude, of: scope, clientID: nil, projectID: nil)
  }

  func store(_ correction: Correction) async throws {
    try await Blocking.run { [corrections] in try corrections.add(correction) }
  }

  func store(_ correction: Correction, shownFor input: CalculationInput) async throws -> CorrectionAddResult {
    try await Blocking.run { [corrections] in
      do {
        return try corrections.add(correction, ifStoredAre: input.corrections, under: input.config)
      } catch {
        guard Self.holds(corrections, where: { $0 == correction }) else { throw error }
        return .added
      }
    }
  }

  func revert(_ correction: Correction) async throws {
    let moment = now()
    try await Blocking.run { [corrections] in
      do {
        try corrections.revert(correctionID: correction.id, at: moment)
      } catch {
        guard Self.holds(corrections, where: { $0.id == correction.id && $0.revertedAt != nil }) else { throw error }
      }
    }
  }

  func pin(_ pin: Pin) async throws {
    try await insert(.pinStarted(clientID: pin.clientID, projectID: pin.projectID))
  }

  func unpin() async throws { try await insert(.pinEnded) }

  // A write can be done although it threw. When this read fails too, the error of the write is the one to tell.
  private static func holds(
    _ corrections: any CorrectionStoring, where matches: (Correction) -> Bool
  ) -> Bool {
    (try? corrections.corrections())?.contains(where: matches) ?? false
  }

  private func insert(_ data: ObservationData) async throws {
    let moment = now()
    let observation = Observation(id: UUID().uuidString, source: .manual, at: moment, sessionID: nil, data: data)
    try await Blocking.run { [observations] in _ = try observations.insert([observation], receivedAt: moment) }
  }

  private func correction(
    _ kind: CorrectionKind, of scope: Scope, clientID: String?, projectID: String?
  ) -> Correction {
    Correction(
      id: UUID().uuidString, kind: kind, sessionID: scope.sessionID, startAt: scope.range?.start,
      endAt: scope.range?.end, clientID: clientID, projectID: projectID, createdAt: now(), revertedAt: nil)
  }
}

extension Actions.Scope {
  fileprivate var sessionID: String? {
    switch self {
    case .session(let id), .sessionDuring(let id, _): id
    case .time: nil
    }
  }

  fileprivate var range: TimeRange? {
    switch self {
    case .time(let range), .sessionDuring(_, let range): range
    case .session: nil
    }
  }
}
