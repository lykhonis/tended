import TrackerCollect
import TrackerCore

struct Sight {
  let reading: GuardedReading
  let ended: Int64
  let isLate: Bool
  let isTold: Bool
  let front: WindowFront?
  let problem: ObservationProblem?

  var window: ShownWindow? {
    if case .shown(let window) = front { window } else { nil }
  }
}

extension Sight {
  private static let settings = CaptureSettings.defaults.replacing(
    windows: true, chromeTabs: true, excludedSites: [ProofPages.excludedHost])

  fileprivate init(reading: GuardedReading, ended: Int64, isLate: Bool, isTold: Bool) {
    var front: WindowFront?
    var problem: ObservationProblem?
    if case .reading(let window) = reading.timed.content {
      let filtered = WindowPrivacy.filter(window, settings: Self.settings)
      let row = Observation(
        id: "proof", source: .window, at: reading.timed.at, sessionID: nil, data: .windowFront(filtered))
      front = filtered
      do { try row.validate() } catch { problem = error }
    }
    self.init(
      reading: reading, ended: ended, isLate: isLate, isTold: isTold, front: front,
      problem: problem)
  }

  static func read(_ app: FrontApp, with reader: inout WindowReader) async -> TakenReading {
    await reader.reading(of: app, settings: settings)
  }
}

actor FrontWatch {
  typealias Read = @Sendable (FrontApp, inout WindowReader) async -> TakenReading

  private let windows: any WindowSystem
  private let late: LateMark
  private let guardian: ReadingGuard
  private let now: @Sendable () -> Int64
  private let read: Read
  private var reader: WindowReader
  private var sights: [Sight] = []
  private var partStart = 0
  private var asked = 0
  private var lastLook: Task<Sight, Never>?
  private var following: Task<Void, Never>?

  init(
    windows: any WindowSystem, tabs: [any TabReading] = [], late: LateMark = LateMark(), guardian: ReadingGuard,
    now: @escaping @Sendable () -> Int64, read: @escaping Read
  ) {
    self.windows = windows
    self.late = late
    self.guardian = guardian
    self.now = now
    self.read = read
    reader = WindowReader(system: windows, tabs: tabs)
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
    get async { Self.isOver(await sightsOfPart) }
  }

  var isPartOverSoFar: Bool { Self.isOver(sights.dropFirst(partStart)) }

  private static func isOver(_ sights: some Sequence<Sight>) -> Bool { sights.contains { $0.reading.partEnd != nil } }

  var askedSoFar: Int { asked }

  func beginPart() async {
    let upTo = asked
    await untilAskedLooksEnd()
    partStart = upTo
  }

  func sights(from index: Int) -> [Sight] { Array(sights[index...]) }

  func startFollowing() async {
    await stopFollowing()
    let changes = windows.changes()
    following = Task { await follow(changes) }
  }

  func stopFollowing() async {
    following?.cancel()
    await following?.value
    following = nil
  }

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
    let sight = Sight(reading: reading, ended: now(), isLate: late.take(), isTold: isTold)
    sights.append(sight)
    return sight
  }
}
