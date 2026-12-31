import Foundation
import Synchronization
import TrackerCore

struct StoreFailure: Error, Equatable {}

/// What the database would refuse too.
struct RefusedByStore: Error {}

struct StoredVersion: Equatable {
  let source: String
  let document: ConfigDocument
  let origin: ConfigOrigin
  let acceptedAt: Int64
  let acceptedDay: LocalDay
  /// As given with the version, in the same call.
  let applyFrom: LocalDay?
  let fileSHA256: String?
}

/// The rows of the store in memory, with a record of every write.
final class MemoryStore: Sendable {
  enum Write: Equatable {
    case version(Int)
    case action(version: Int, ConfigActionKind, day: LocalDay?)
    case hash(String)
  }

  enum Call: CaseIterable {
    case appendVersion, appendAction, keepHash, read
    /// Each read from the next row on.
    case readAfterRow
  }

  private struct State {
    var versions: [StoredVersion] = []
    var days: [Int: LocalDay] = [:]
    var undone: Set<Int> = []
    var hash: String?
    var references = ConfigReferences(clientIDs: [], projectIDs: [:])
    var captureReviews: Set<Int> = []
    var writes: [Write] = []
    var failing: Set<Call> = []
    var undoCalls: [[Int]] = []
    var beforeReadingReferences: (@Sendable () -> Void)?

    var history: ConfigHistory {
      ConfigHistory(
        versions: versions.enumerated().map { index, stored in
          ConfigVersion(
            version: index + 1, document: stored.document, origin: stored.origin, acceptedAt: stored.acceptedAt,
            appliesFrom: days[index + 1] ?? stored.acceptedDay, undone: undone.contains(index + 1))
        })
    }
  }

  private let state = Mutex(State())
  /// Is told of every row, before anything can follow from it.
  private let onChange: @Sendable (Journal.Event) -> Void

  init(onChange: @escaping @Sendable (Journal.Event) -> Void = { _ in }) { self.onChange = onChange }

  var versions: [StoredVersion] { state.withLock { $0.versions } }
  var writes: [Write] { state.withLock { $0.writes } }
  var hash: String? { state.withLock { $0.hash } }
  var undoCalls: [[Int]] { state.withLock { $0.undoCalls } }
  /// Also while reading fails.
  var history: ConfigHistory { state.withLock { $0.history } }

  func fail(_ calls: Set<Call>) { state.withLock { $0.failing = calls } }
  func name(_ references: ConfigReferences) { state.withLock { $0.references = references } }
  func beforeReadingReferencesOnce(_ work: @escaping @Sendable () -> Void) {
    state.withLock { $0.beforeReadingReferences = work }
  }
  func forgetWrites() {
    state.withLock {
      $0.writes = []
      $0.undoCalls = []
    }
  }

  /// What `ConfigStoring` offers, for one running service.
  func connection(_ power: Power) -> any ConfigStoring { Connection(store: self, power: power) }

  private func call<Value>(_ call: Call, _ work: (inout sending State) throws -> sending Value) throws -> sending Value
  {
    try state.withLock { state in
      guard !state.failing.contains(call) else { throw StoreFailure() }
      if state.failing.contains(.readAfterRow), call == .appendVersion || call == .appendAction {
        state.failing.insert(.read)
      }
      return try work(&state)
    }
  }

  private struct Connection: ConfigStoring {
    let store: MemoryStore
    let power: Power

    func appendConfigVersion(
      source: String, document: ConfigDocument, origin: ConfigOrigin, acceptedAt: Int64, acceptedDay: LocalDay,
      applyFrom: LocalDay?, fileSHA256: String?
    ) throws -> Int {
      try refuse(unless: ZoneHistory.isDay(acceptedDay) && applyFrom.map(ZoneHistory.isDay) ?? true)
      return try power.run("store version") {
        try store.call(.appendVersion) { state in
          state.versions.append(
            StoredVersion(
              source: source, document: document, origin: origin, acceptedAt: acceptedAt, acceptedDay: acceptedDay,
              applyFrom: applyFrom, fileSHA256: fileSHA256))
          let number = state.versions.count
          state.days[number] = applyFrom
          state.hash = fileSHA256 ?? state.hash
          state.writes.append(.version(number))
          store.onChange(.stored(source, document, origin, day: applyFrom ?? acceptedDay))
          return number
        }
      }
    }

    func appendConfigApplyFrom(version: Int, day: LocalDay, at: Int64) throws {
      try refuse(unless: ZoneHistory.isDay(day) && store.versions.indices.contains(version - 1))
      try power.run("store applyFrom") {
        try store.call(.appendAction) { state in
          state.days[version] = day
          store.onChange(.applied(version, day: day))
          state.writes.append(.action(version: version, .applyFrom, day: day))
        }
      }
    }

    func appendConfigUndo(
      versions: [Int], at: Int64, unlessBlocked blockers: @Sendable (ConfigReferences) -> [String]
    ) throws -> ConfigUndoOutcome {
      try power.run("store undo") {
        let work = store.state.withLock { state in
          defer { state.beforeReadingReferences = nil }
          state.undoCalls.append(versions)
          return state.beforeReadingReferences
        }
        work?()
        return try store.call(.appendAction) { state in
          let found = blockers(state.references)
          guard found.isEmpty else { return .blocked(found) }
          try refuse(unless: versions.allSatisfy { state.versions.indices.contains($0 - 1) })
          for version in versions.sorted(by: >) {
            state.undone.insert(version)
            store.onChange(.undone(version))
            state.writes.append(.action(version: version, .undo, day: nil))
          }
          return .stored
        }
      }
    }

    func configHistory() throws -> ConfigHistory { try read { $0.history } }

    func configSource(version: Int) throws -> String {
      try refuse(unless: store.versions.indices.contains(version - 1))
      return try read { $0.versions[version - 1].source }
    }

    func configFileHash() throws -> String? { try read { $0.hash } }

    func setConfigFileHash(_ sha256: String) throws {
      try power.run("keep hash") {
        try store.call(.keepHash) { state in
          state.hash = sha256
          store.onChange(.kept(sha256))
          state.writes.append(.hash(sha256))
        }
      }
    }

    func appendCaptureReview(version: Int, at: Int64) throws {
      try refuse(unless: store.versions.indices.contains(version - 1))
      try power.run("store capture review") {
        try store.call(.appendAction) { state in _ = state.captureReviews.insert(version) }
      }
    }

    func captureReviewedThrough() throws -> Int { try read { $0.captureReviews.max() ?? 0 } }

    private func refuse(unless isAccepted: Bool) throws {
      guard isAccepted else { throw RefusedByStore() }
    }

    private func read<Value: Sendable>(_ work: (State) -> Value) throws -> Value {
      guard power.isOn else { throw Stopped() }
      return try store.call(.read) { work($0) }
    }
  }
}
