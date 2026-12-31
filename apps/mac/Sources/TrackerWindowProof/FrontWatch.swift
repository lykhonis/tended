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

  static func read(_ app: FrontApp, with reader: inout WindowReader) async -> TakenReading {
    await reader.reading(of: app, settings: settings)
  }
}

actor FrontWatch {
  typealias Read = @Sendable (FrontApp, inout WindowReader) async -> TakenReading

  private let windows: any WindowSystem
  private let guardian: ReadingGuard
  private let now: @Sendable () -> Int64
  private let read: Read
  private var reader: WindowReader
  private var sights: [Sight] = []
  private var partStart = 0
  private var asked = 0
  private var lastLook: Task<Sight, Never>?

  init(windows: any WindowSystem, guardian: ReadingGuard, now: @escaping @Sendable () -> Int64, read: @escaping Read) {
    self.windows = windows
    self.guardian = guardian
    self.now = now
    self.read = read
    reader = WindowReader(system: windows, tabs: [])
  }

  var count: Int {
    get async {
      let upTo = asked
      await untilAskedLooksEnd()
      return upTo
    }
  }

  var sightsOfPart: [Sight] {
    get async {
      let part = partStart..<asked
      await untilAskedLooksEnd()
      return Array(sights[part])
    }
  }

  var isPartOver: Bool {
    get async { await sightsOfPart.contains { $0.reading.showedOther } }
  }

  func beginPart() async {
    let upTo = asked
    await untilAskedLooksEnd()
    partStart = upTo
  }

  func sights(from index: Int) -> [Sight] { Array(sights[index...]) }

  func follow(_ changes: AsyncStream<Void>) async {
    for await _ in changes { await look(isTold: true) }
  }

  @discardableResult
  func look(isTold: Bool = false) async -> Sight {
    let before = lastLook
    asked += 1
    let look = Task {
      _ = await before?.value
      return await take(isTold: isTold)
    }
    lastLook = look
    return await look.value
  }

  private func untilAskedLooksEnd() async {
    _ = await lastLook?.value
  }

  private func take(isTold: Bool) async -> Sight {
    let read = read
    var local = reader
    let reading = await guardian.reading(at: now(), of: windows.frontApp()) { await read($0, &local) }
    reader = local
    let sight = Sight(reading: reading, isTold: isTold)
    sights.append(sight)
    return sight
  }
}
