import TrackerCore

struct UnreadableTab: Error {
  static let late = UnreadableTab(failure: .failed, isLate: true)

  let failure: TabFailure
  let isLate: Bool

  init(_ failure: TabFailure) { self.init(failure: failure, isLate: false) }

  private init(failure: TabFailure, isLate: Bool) {
    self.failure = failure
    self.isLate = isLate
  }
}
