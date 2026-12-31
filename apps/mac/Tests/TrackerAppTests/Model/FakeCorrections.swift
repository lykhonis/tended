import Foundation
import TrackerCore
import TrackerStore

final class FakeCorrections: CorrectionStoring {
  enum Call: Equatable {
    case add(Correction)
    case addBeside(Correction, known: [Correction], config: ConfigHistory)
    case revert(String, at: Int64)
  }

  enum Failure { case inPlaceOfTheWrite, afterTheWrite }

  static let error = SampleError("database is locked")
  static let readError = SampleError("disk I/O error")

  let stored: SharedValue<[Correction]>
  let config: SharedValue<ConfigHistory>
  let calls = SharedValue<[Call]>([])
  let callsOnMainThread = SharedValue(0)
  let isHeld = SharedValue(false)
  let failure = SharedValue<Failure?>(nil)
  let readsFail = SharedValue(false)

  init(_ corrections: [Correction] = [], config: ConfigHistory = ConfigHistory(versions: [])) {
    stored = SharedValue(corrections)
    self.config = SharedValue(config)
  }

  func corrections() throws -> [Correction] {
    if readsFail.value { throw Self.readError }
    return stored.value
  }

  func add(_ correction: Correction) throws {
    try write(.add(correction)) { stored.update { $0.append(correction) } }
  }

  func add(
    _ correction: Correction, ifStoredAre known: [Correction], under config: ConfigHistory
  ) throws -> CorrectionAddResult {
    try write(.addBeside(correction, known: known, config: config)) {
      if stored.value.contains(correction) { return .added }
      guard stored.value == known else { return .correctionsChanged }
      guard self.config.value == config else { return .configChanged }
      stored.update { $0.append(correction) }
      return .added
    }
  }

  func revert(correctionID: String, at moment: Int64) throws {
    try write(.revert(correctionID, at: moment)) {
      guard let place = stored.value.firstIndex(where: { $0.id == correctionID }) else {
        throw CorrectionStoreError.unknownCorrection(id: correctionID)
      }
      guard stored.value[place].revertedAt == nil else {
        throw CorrectionStoreError.alreadyReverted(id: correctionID)
      }
      stored.update { $0[place] = $0[place].reverted(at: moment) }
    }
  }

  private func write<Answer>(_ call: Call, _ change: () throws -> Answer) throws -> Answer {
    calls.update { $0.append(call) }
    if Thread.isMainThread { callsOnMainThread.update { $0 += 1 } }
    hold { isHeld.value }
    if failure.value == .inPlaceOfTheWrite { throw Self.error }
    let answer = try change()
    if failure.value == .afterTheWrite { throw Self.error }
    return answer
  }
}

extension Correction {
  func reverted(at moment: Int64) -> Correction {
    Correction(
      id: id, kind: kind, sessionID: sessionID, startAt: startAt, endAt: endAt, clientID: clientID,
      projectID: projectID, createdAt: createdAt, revertedAt: moment)
  }
}
