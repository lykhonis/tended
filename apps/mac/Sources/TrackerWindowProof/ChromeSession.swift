import TrackerCore

struct PartStopped: Error {
  enum Cause {
    case late, wrongPage, other
  }

  let finding: Finding
  let cause: Cause

  init(_ finding: Finding, _ cause: Cause = .other) {
    self.finding = finding
    self.cause = cause
  }

  init(_ name: String, _ seen: Seen) {
    self.init(.failed("\(name): \(seen.words)"), seen.isLate ? .late : .other)
  }

  init(_ failure: StartFailure) { self.init(Finding(outcome: failure.outcome, seen: failure.words)) }
}

private final class Expected {
  var inFront: [InFront] = [.page(ProofPages.start)]
  var checked = 0
  var weighed = 0
}

struct ChromeSession {
  private static let positions = 11
  private static let positionAtTheEnd = 9
  private static let looksAtTheEnd = 5

  let stage: Stage
  let route: TabRoute
  let processID: Int32
  private let expected = Expected()

  static func run(
    on stage: Stage, reading route: TabRoute, _ body: (ChromeSession) async throws -> Finding
  ) async throws -> Finding {
    do {
      let session = try await start(on: stage, reading: route)
      let finding = try await body(session)
      if finding.outcome != .failed { try await session.checkPages("After the last change") }
      return finding
    } catch let stopped as PartStopped {
      return stopped.finding
    }
  }

  private static func start(on stage: Stage, reading route: TabRoute) async throws -> ChromeSession {
    switch try await stage.start(stage.files.chrome(), until: ProofPages.start.isShown(by:)) {
    case .failure(let failure): throw PartStopped(failure)
    case .success(let started):
      try requireSight(of: "The first page", started.seen)
      return ChromeSession(stage: stage, route: route, processID: started.processID)
    }
  }

  private static func requireSight(of name: String, _ seen: Seen) throws {
    switch seen {
    case .told, .toldAndReadLater, .seen: return
    case .missed, .notTaken: throw PartStopped(name, seen)
    }
  }

  func drive(_ command: ChromeCommand) async throws {
    _ = try await answer(to: command)
  }

  func make(_ command: ChromeCommand) async throws -> String {
    guard let id = try await answer(to: command) else {
      throw PartStopped(.failed("Chrome did not name what it made"))
    }
    return id
  }

  private func answer(to command: ChromeCommand) async throws -> String? {
    try Task.checkCancellation()
    guard await stage.mayAct(on: processID, amongLooks: true) else {
      throw PartStopped(.failed("Nothing more was sent, because the part was over or Chrome had ended"))
    }
    switch await stage.system.chrome.perform(command, in: processID) {
    case .success(let id): return id
    case .failure(.notPermitted): throw PartStopped(.automation(.refused))
    case .failure(let failure): throw PartStopped(.failed("Chrome did not take a change, because \(failure.words)"))
    }
  }

  func raiseOtherWindow() async throws {
    guard await stage.raiseOtherWindow(processID, amongLooks: true) else {
      throw PartStopped(.failed("Another window could not be brought to the front"))
    }
  }

  func show<Made>(
    _ name: String, _ next: InFront, passing: [InFront] = [], by act: () async throws -> Made
  ) async throws -> Made {
    let (seen, made) = try await change(name, to: next, passing: passing, until: isRead(next), by: act)
    try Self.requireSight(of: name, seen)
    hasArrived(at: next)
    return made
  }

  func hasArrived(at next: InFront) { expected.inFront = [next] }

  func timeUntilTold(_ name: String, _ next: InFront, by act: () async throws -> Void) async throws -> Int64? {
    let (seen, _) = try await change(name, to: next, passing: [], until: next.isShown, by: act)
    let time: Int64?
    switch seen {
    case .told(_, let milliseconds): time = milliseconds
    case .toldAndReadLater: time = nil
    case .seen, .missed, .notTaken: throw PartStopped(name, seen)
    }
    hasArrived(at: next)
    return time
  }

  private func change<Made>(
    _ name: String, to next: InFront, passing: [InFront], until isExpected: (Sight) -> Bool,
    by act: () async throws -> Made
  ) async throws -> (seen: Seen, made: Made) {
    var made: Made?
    let seen = try await stage.seen(
      after: {
        made = try await act()
        return true
      }, until: isExpected)
    try await checkPages(name, passing + [next])
    guard let made else { throw PartStopped(name, seen) }
    return (seen, made)
  }

  func checkPages(_ name: String, _ next: [InFront] = []) async throws {
    expected.inFront += next
    if try await uncheckedSights().contains(where: { $0.shows(otherThan: expected.inFront) }) {
      throw PartStopped(
        .failed("\(name): a reading gave a page that was neither the one before nor the one after"), .wrongPage)
    }
  }

  func uncheckedSights() async throws -> [Sight] {
    let sights = await stage.watch.sightsOfPart
    defer { expected.checked = sights.count }
    let unchecked = Array(sights.dropFirst(expected.checked))
    if let leak = unchecked.lazy.compactMap({ $0.window?.leak }).first {
      throw PartStopped(.failed(leak), .wrongPage)
    }
    return unchecked
  }

  func isRead(_ expected: InFront) -> (Sight) -> Bool { { expected.isRead(by: $0, with: route) } }

  // The positions put the change before, between and after the requests of a reading.
  func turn(_ number: Int, settling: Duration? = nil, _ act: () async throws -> Void) async throws -> Turn {
    let watch = stage.watch
    let mark = await watch.count
    let position = abs(number) % Self.positions
    let offset = await readingTime() * Int64(position) / Int64(Self.positionAtTheEnd)
    let change: TimedChange
    if position == 0 {
      change = try await timed(act)
    } else {
      async let during = watch.look()
      try await stage.system.pause(.microseconds(offset))
      change = try await timed(act)
      _ = await during
    }
    await watch.look()
    if let settling {
      try await stage.system.pause(settling)
      await watch.look()
    }
    let sights = await watch.sights(from: mark)
    let after = sights.enumerated().filter { place, sight in
      mark + place >= change.asked || sight.reading.timed.at > change.end
    }
    let isInside = sights.contains {
      !$0.isLate && $0.reading.timed.at < change.start && change.end < $0.ended
    }
    return Turn(sights: sights, after: after.map(\.element), isInsideAReading: isInside)
  }

  private struct TimedChange {
    let start: Int64
    let end: Int64
    let asked: Int
  }

  private func timed(_ act: () async throws -> Void) async throws -> TimedChange {
    let start = stage.system.now()
    try await act()
    return TimedChange(start: start, end: stage.system.now(), asked: await stage.watch.askedSoFar)
  }

  private func readingTime() async -> Int64 {
    let sights = await stage.watch.sightsOfPart.filter { !$0.isLate }
    let alike = sights.filter { $0.isWithheld == sights.last?.isWithheld }
    let times = alike.map { ($0.ended - $0.reading.timed.at) * 1000 }.sorted()
    return times.isEmpty ? 0 : times[times.count / 2]
  }

  func stand(_ expected: InFront, for seconds: Int) async throws -> Standing {
    let watch = stage.watch
    for _ in 0..<seconds { try await stage.system.pause(.seconds(1)) }
    var last = await watch.look()
    for _ in 1..<Self.looksAtTheEnd where last.isLate { last = await watch.look() }
    let sights = try await uncheckedSights()
    guard sights.allSatisfy({ $0.isLate || isRead(expected)($0) }) else { return .left }
    return last.isLate ? .unknown : .stood(sights)
  }

  func unweighedSights() async -> [Sight] {
    let sights = await stage.watch.sightsOfPart
    defer { expected.weighed = sights.count }
    return Array(sights.dropFirst(expected.weighed))
  }

  func checkTimes(_ kind: String = "readings") async throws -> String {
    let sights = await unweighedSights()
    return try SlowShare.check(sights.count(where: \.isLate), of: sights.count, kind)
  }
}

enum Standing {
  case stood([Sight])
  case left, unknown
}
