import Synchronization
import TrackerCollect
import TrackerCore

@testable import TrackerWindowProof

actor SlowReads {
  private(set) var started: [Int32] = []
  private var held: [CheckedContinuation<Void, Never>] = []
  private var waiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []
  private let events: Events

  init(events: Events = Events()) {
    self.events = events
  }

  static func reading(of app: FrontApp) -> WindowReading {
    WindowReading(
      app: app.bundleID, appName: app.name, webAddressApps: [], declaresWebAddresses: false, manifestParent: nil,
      startAddress: nil, title: "Tended proof", document: nil, documentKind: nil, tab: nil)
  }

  func read(_ app: FrontApp) async -> TakenReading {
    started.append(app.processID)
    events.add("start \(app.processID)")
    let ready = waiters.filter { $0.count <= started.count }
    waiters.removeAll { $0.count <= started.count }
    for waiter in ready { waiter.continuation.resume() }
    await withCheckedContinuation { held.append($0) }
    events.add("end \(app.processID)")
    return TakenReading(reading: Self.reading(of: app), failure: nil)
  }

  func untilStarted(_ count: Int) async {
    guard started.count < count else { return }
    await withCheckedContinuation { waiters.append((count, $0)) }
  }

  func letGoOfNext() {
    held.removeFirst().resume()
  }
}

final class Events: Sendable {
  private let list = Mutex<[String]>([])

  var all: [String] { list.withLock { $0 } }

  func add(_ event: String) {
    list.withLock { $0.append(event) }
  }
}
