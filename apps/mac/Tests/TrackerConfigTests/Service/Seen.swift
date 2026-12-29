import Synchronization

/// What a test saw while the service was at work.
final class Seen: Sendable {
  private let values = Mutex<[String?]>([])
  var all: [String?] { values.withLock { $0 } }
  func add(_ value: String?) { values.withLock { $0.append(value) } }
}
