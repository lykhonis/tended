import TrackerCollect
import TrackerCore

struct Sight {
  let reading: GuardedReading
  let isTold: Bool
  let front: WindowFront?
  let problem: ObservationProblem?

  var window: ShownWindow? {
    if case .shown(let window) = front { window } else { nil }
  }
}

extension Sight {
  private static let settings = CaptureSettings.defaults.replacing(windows: true)

  fileprivate init(reading: GuardedReading, isTold: Bool) {
    guard case .reading(let window) = reading.timed.content else {
      self.init(reading: reading, isTold: isTold, front: nil, problem: nil)
      return
    }
    let front = WindowPrivacy.filter(window, settings: Self.settings)
    let row = Observation(
      id: "proof", source: .window, at: reading.timed.at, sessionID: nil, data: .windowFront(front))
    do {
      try row.validate()
      self.init(reading: reading, isTold: isTold, front: front, problem: nil)
    } catch {
      self.init(reading: reading, isTold: isTold, front: front, problem: error)
    }
  }

  fileprivate static func read(_ app: FrontApp, with reader: inout WindowReader) -> TakenReading {
    reader.reading(of: app, settings: settings)
  }
}

actor FrontWatch {
  private let windows: any WindowSystem
  private let guardian: ReadingGuard
  private let now: @Sendable () -> Int64
  private var reader: WindowReader
  private var sights: [Sight] = []
  private var partStart = 0

  init(windows: any WindowSystem, guardian: ReadingGuard, now: @escaping @Sendable () -> Int64) {
    self.windows = windows
    self.guardian = guardian
    self.now = now
    reader = WindowReader(system: windows)
  }

  var count: Int { sights.count }
  var sightsOfPart: [Sight] { sights(from: partStart) }
  var hasSeenOther: Bool { sightsOfPart.contains { $0.reading.showedOther } }

  func beginPart() { partStart = sights.count }

  func sights(from index: Int) -> [Sight] { Array(sights[index...]) }

  func follow(_ changes: AsyncStream<Void>) async {
    for await _ in changes { look(isTold: true) }
  }

  @discardableResult
  func look(isTold: Bool = false) -> Sight {
    let reading = guardian.reading(at: now(), of: windows.frontApp()) { Sight.read($0, with: &reader) }
    let sight = Sight(reading: reading, isTold: isTold)
    sights.append(sight)
    return sight
  }
}
