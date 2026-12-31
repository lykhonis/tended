import Observation

// One by one: the type `Observation` would hide the module `@Observable` needs.
import struct TrackerCore.CalculationInput
import protocol TrackerCore.CalculationLoading
import struct TrackerCore.Correction
import struct TrackerCore.LineDifference
import protocol TrackerCore.SnapshotStoring
import struct TrackerCore.UnassignedTime

@MainActor @Observable
final class AssignEffect {
  struct Asked: Equatable {
    let correction: Correction
    let sessionTitle: String?
  }

  enum State: Equatable {
    case idle
    case loading(Asked)
    case ready(Asked, Effect)
    case storing(Asked, Effect)
    case assigned(Asked)
    case reverting(Asked)
    case refused(Asked, Refusal)
  }

  enum Refusal: Equatable { case correctionsChanged, configChanged }

  struct Effect: Equatable, Sendable {
    let lines: [Line]
    let unassignedBefore: UnassignedTime
    let unassignedAfter: UnassignedTime

    var changesNothing: Bool { lines.isEmpty && unassignedBefore == unassignedAfter }
  }

  struct Line: Equatable, Sendable {
    let difference: LineDifference
    let client: String
    let project: String?
    let isInSavedReport: Bool
  }

  private(set) var state = State.idle
  private(set) var failure: Explanation?

  @ObservationIgnored private var shownFor: CalculationInput?
  @ObservationIgnored private var loading: Task<Void, Never>?
  @ObservationIgnored private var hasPlaceGoneAway = false

  private let calculation: any CalculationLoading
  private let snapshots: any SnapshotStoring
  private let actions: Actions

  init(calculation: any CalculationLoading, snapshots: any SnapshotStoring, actions: Actions) {
    self.calculation = calculation
    self.snapshots = snapshots
    self.actions = actions
  }

  func ask(_ correction: Correction, sessionTitle: String?, in input: CalculationInput) {
    guard !isWriting else { return }
    let asked = Asked(correction: correction, sessionTitle: sessionTitle)
    startAgain(as: .loading(asked))
    loading = Task { await load(asked, in: input) }
  }

  func assign() async {
    guard case .ready(let asked, let effect) = state, let input = shownFor else { return }
    begin(.storing(asked, effect))
    do {
      switch try await actions.store(asked.correction, shownFor: input) {
      case .added: state = hasPlaceGoneAway ? .idle : .assigned(asked)
      case .correctionsChanged: state = .refused(asked, .correctionsChanged)
      case .configChanged: state = .refused(asked, .configChanged)
      }
      shownFor = nil
    } catch {
      state = .ready(asked, effect)
      failure = .of(error, otherwise: "The assignment could not be stored.")
    }
  }

  func undo() async {
    guard case .assigned(let asked) = state else { return }
    begin(.reverting(asked))
    do {
      try await actions.revert(asked.correction)
      state = .idle
    } catch {
      state = .assigned(asked)
      failure = .of(error, otherwise: "The assignment could not be undone.")
    }
  }

  func cancel() {
    if isWriting {
      hasPlaceGoneAway = true
    } else {
      startAgain(as: .idle)
    }
  }

  private var isWriting: Bool {
    switch state {
    case .storing, .reverting: true
    case .idle, .loading, .ready, .assigned, .refused: false
    }
  }

  private func startAgain(as next: State) {
    loading?.cancel()
    (state, failure, shownFor) = (next, nil, nil)
  }

  private func begin(_ write: State) {
    (state, failure, hasPlaceGoneAway) = (write, nil, false)
  }

  private func load(_ asked: Asked, in input: CalculationInput) async {
    do {
      let loaded = try await LoadedEffect.load(asked.correction, in: input, from: calculation, snapshots: snapshots)
      guard !Task.isCancelled else { return }
      (state, shownFor) = (.ready(asked, loaded.effect), loaded.input)
    } catch {
      guard !Task.isCancelled else { return }
      state = .idle
      failure = .of(error, otherwise: "The effect could not be calculated.")
    }
  }
}
