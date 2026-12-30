import Observation

@MainActor @Observable
final class NoticeMark {
  private(set) var version: Int?
  private var highestShown: Int?

  var isUnseen: Bool {
    guard let version else { return false }
    return highestShown.map { version > $0 } ?? true
  }

  func noticed(version: Int?) { self.version = version }

  func shown(version: Int) { highestShown = max(highestShown ?? version, version) }
}
