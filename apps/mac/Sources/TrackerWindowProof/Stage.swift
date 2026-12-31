import TrackerCore

enum Seen {
  static let toldWithin: Int64 = 1000

  case told(Sight, milliseconds: Int64)
  case seen(Sight)
  case missed(last: Sight?)
  case notTaken

  var window: ShownWindow? {
    switch self {
    case .told(let sight, _), .seen(let sight): sight.window
    case .missed(let last): last?.window
    case .notTaken: nil
    }
  }

  var words: String {
    switch self {
    case .told: "told within \(Self.toldWithin / 1000) s"
    case .seen: "not told within \(Self.toldWithin / 1000) s, only seen by looking"
    case .missed(let last): "not seen\(last?.failure.map { ", the last reading failed with \($0)" } ?? "")"
    case .notTaken: "the app did not take the change"
    }
  }
}

extension Sight {
  fileprivate var failure: String? { reading.failure.map { "\($0)" } }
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
    guard case .success(let processID) = started else { return started }
    switch system.processes.entrance(of: processID, askedAt: askedAt) {
    case .ranBefore: return .failure(.ranBefore)
    case .ended: return .failure(.ended)
    case .entered(let startTime):
      try startedApps.add(
        StartedApp(app: launch.app, processID: processID, startTime: startTime, folder: files.path))
      system.guardian.enter(processID, startedAt: startTime, showing: launch.windows)
      return system.guardian.mayRead(processID) ? started : .failure(.ended)
    }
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

  func raiseOtherWindow(_ processID: Int32) async -> Bool {
    await mayAct(on: processID) && system.apps.raiseOtherWindow(processID)
  }

  private func mayAct(on processID: Int32) async -> Bool {
    let isPartOver = await watch.isPartOver
    return !isPartOver && system.guardian.mayRead(processID)
  }

  func quitAll() async throws -> Bool {
    let started = startedApps.toQuit
    for app in started { system.apps.askToQuit(app.processID) }
    var turns = 0
    while started.contains(where: startedApps.isRunning), turns < Self.turnsToQuit {
      try await system.pause(.milliseconds(100))
      turns += 1
    }
    for app in started { system.guardian.letGo(app.processID) }
    startedApps.haveBeenAsked(started)
    return !started.contains(where: startedApps.isRunning)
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
    repeat {
      if await watch.isPartOver { break }
      let isLate = system.now() - start > Seen.toldWithin
      try await system.pause(.milliseconds(isLate ? 500 : 100))
      for sight in await watch.sights(from: mark) where sight.isTold {
        if isExpected(sight), sight.reading.timed.at - start <= Seen.toldWithin {
          return .told(sight, milliseconds: max(0, sight.reading.timed.at - start))
        }
      }
      if system.now() - start > Seen.toldWithin {
        let sight = await watch.look()
        if isExpected(sight) { return .seen(sight) }
        last = sight
      }
    } while system.now() - start < Self.patience
    return .missed(last: last)
  }
}
