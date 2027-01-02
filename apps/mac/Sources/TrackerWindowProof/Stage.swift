import TrackerCore

enum Seen {
  static let toldWithin: Int64 = 1000
  static let notInTime = "could not be read in time; nothing of the page was held"

  case told(Sight, milliseconds: Int64)
  case toldAndReadLater(Sight)
  case seen(Sight)
  case missed(last: Sight?)
  case notTaken

  var window: ShownWindow? {
    switch self {
    case .told(let sight, _), .toldAndReadLater(let sight), .seen(let sight): sight.window
    case .missed(let last): last?.window
    case .notTaken: nil
    }
  }

  var isLate: Bool {
    if case .missed(let last?) = self { last.isLate } else { false }
  }

  var words: String {
    switch self {
    case .told: "told within \(Self.toldWithin / 1000) s"
    case .toldAndReadLater: "told, and only read by a later look"
    case .seen: "not told within \(Self.toldWithin / 1000) s, only seen by looking"
    case .missed:
      isLate ? Self.notInTime : "not seen\(whyTheLastReadingFailed.map { ", and the last reading \($0)" } ?? "")"
    case .notTaken: "the app did not take the change"
    }
  }

  private var whyTheLastReadingFailed: String? {
    guard case .missed(let last?) = self else { return nil }
    return last.reading.failure?.words ?? last.reading.tabFailure?.words
  }
}

struct Told {
  let window: ShownWindow
  let milliseconds: Int64
}

enum Change {
  case told(Told)
  case failed(String)
}

struct Stage {
  private static let patience: Int64 = 30_000
  private static let patienceForTheLock: Int64 = 10_000
  private static let turnsToQuit = 100
  private static let settling = Duration.seconds(1)

  let files: ProofFiles
  let folder: ProofFolder
  let system: ProofSystem
  let watch: FrontWatch
  let startedApps: StartedApps

  func isInstalled(_ app: ProofApp) -> Bool { system.apps.isInstalled(app) }

  private func start(_ launch: AppLaunch) async throws -> Result<Int32, StartFailure> {
    if await watch.isPartOver { return .failure(.partEnded) }
    let askedAt = system.now()
    let started = await system.apps.start(launch)
    guard case .success(let processID) = started else {
      try await rememberTheHolder(of: launch, askedAt: askedAt)
      return started
    }
    switch system.processes.entrance(of: processID, askedAt: askedAt) {
    case .ranBefore: return .failure(.ranBefore)
    case .ended:
      try await rememberTheHolder(of: launch, askedAt: askedAt)
      return .failure(launch.profile == nil ? .ended : .endedBeforeItWasRead)
    case .entered(let startTime):
      try startedApps.add(
        StartedApp(app: launch.app, processID: processID, startTime: startTime, folder: files.path))
      if let failure = try await whyNotToRead(processID, startedAt: startTime, launch, askedAt: askedAt) {
        return .failure(failure)
      }
      system.guardian.enter(processID, startedAt: startTime, showing: launch.windows)
      // Who follows changes gives up on an app that may not be read, and the owner can take minutes to allow it.
      await watch.startFollowing()
      return system.guardian.mayRead(processID) ? started : .failure(.ended)
    }
  }

  private func whyNotToRead(
    _ processID: Int32, startedAt startTime: Int64, _ launch: AppLaunch, askedAt: Int64
  ) async throws -> StartFailure? {
    guard launch.profile != nil else { return nil }
    let holder = try await rememberTheHolder(of: launch, askedAt: askedAt, unlessItIs: processID)
    guard system.processes.startTime(processID) == startTime else { return .endedBeforeItWasRead }
    guard holder == processID else { return .notNamedByItsLock }
    let answer = await system.chrome.automation(for: processID)
    try Task.checkCancellation()
    return answer == .allowed ? nil : .automation(answer)
  }

  @discardableResult
  private func rememberTheHolder(
    of launch: AppLaunch, askedAt: Int64, unlessItIs started: Int32? = nil
  ) async throws -> Int32? {
    guard let profile = launch.profile else { return nil }
    let holder = try await holder(ofTheLockIn: profile)
    if let holder, holder != started,
      case .entered(let startTime) = system.processes.entrance(of: holder, askedAt: askedAt),
      system.apps.bundleIdentifier(of: holder) == launch.app.bundleIdentifier
    {
      try startedApps.add(
        StartedApp(app: launch.app, processID: holder, startTime: startTime, folder: files.path))
    }
    try Task.checkCancellation()
    return holder
  }

  private func holder(ofTheLockIn profile: String) async throws -> Int32? {
    let end = system.now() + Self.patienceForTheLock
    while !Task.isCancelled, system.now() < end {
      if let holder = try ProfileLock.processID(in: profile) { return holder }
      // A cancelled pause ends the loop by its condition.
      try? await system.pause(.milliseconds(100))
    }
    return try ProfileLock.processID(in: profile)
  }

  func start(
    _ launch: AppLaunch, until isExpected: (ShownWindow) -> Bool
  ) async throws -> Result<(processID: Int32, seen: Seen), StartFailure> {
    let mark = await watch.count
    switch try await start(launch) {
    case .failure(let failure): return .failure(failure)
    case .success(let processID):
      let seen = try await seen(from: mark, since: system.now(), until: { $0.window.map(isExpected) ?? false })
      return .success((processID, seen))
    }
  }

  func bringToFront(_ processID: Int32) async -> Bool {
    await mayAct(on: processID) && system.apps.bringToFront(processID)
  }

  func raiseOtherWindow(_ processID: Int32, amongLooks: Bool = false) async -> Bool {
    await mayAct(on: processID, amongLooks: amongLooks) && system.apps.raiseOtherWindow(processID)
  }

  func mayAct(on processID: Int32, amongLooks: Bool = false) async -> Bool {
    let isPartOver = amongLooks ? await watch.isPartOverSoFar : await watch.isPartOver
    return !isPartOver && system.guardian.mayRead(processID)
  }

  func quitAll() async throws -> [StartedApp] {
    let started = startedApps.toQuit
    for app in started { system.apps.askToQuit(app.processID) }
    var turns = 0
    while started.contains(where: startedApps.isRunning), turns < Self.turnsToQuit {
      try await system.pause(.milliseconds(100))
      turns += 1
    }
    for app in started { system.guardian.letGo(app.processID) }
    startedApps.haveBeenAsked(started)
    return started.filter(startedApps.isRunning)
  }

  func seen(after act: () async throws -> Bool, until isExpected: (Sight) -> Bool) async throws -> Seen {
    try await system.pause(Self.settling)
    let mark = await watch.count
    guard try await act() else { return .notTaken }
    return try await seen(from: mark, since: system.now(), until: isExpected)
  }

  func change(
    _ name: String, by act: () async throws -> Bool, until isExpected: (ShownWindow) -> Bool
  ) async throws -> Change {
    let seen = try await seen(after: act, until: { $0.window.map(isExpected) ?? false })
    if case .told(_, let milliseconds) = seen, let window = seen.window {
      return .told(Told(window: window, milliseconds: milliseconds))
    }
    return .failed("\(name): \(seen.words)")
  }

  private func seen(from mark: Int, since start: Int64, until isExpected: (Sight) -> Bool) async throws -> Seen {
    var last: Sight?
    var isToldTooSlowly = false
    repeat {
      if await watch.isPartOver { break }
      let isLate = system.now() - start > Seen.toldWithin
      try await system.pause(.milliseconds(isLate ? 500 : 100))
      for sight in await watch.sights(from: mark) where sight.isTold {
        guard sight.reading.timed.at - start <= Seen.toldWithin else { continue }
        if sight.isLate { isToldTooSlowly = true }
        if isExpected(sight) {
          return .told(sight, milliseconds: max(0, sight.reading.timed.at - start))
        }
      }
      if system.now() - start > Seen.toldWithin {
        let sight = await watch.look()
        if isExpected(sight) { return isToldTooSlowly ? .toldAndReadLater(sight) : .seen(sight) }
        if last == nil || !sight.isLate { last = sight }
      }
    } while system.now() - start < Self.patience
    return .missed(last: last)
  }
}
