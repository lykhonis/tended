import TrackerCore

enum Sighting {
  case told(ShownWindow, milliseconds: Int64)
  case seen(ShownWindow)
  case missed(last: ShownWindow?, failure: WindowReadFailure?)

  var window: ShownWindow? {
    switch self {
    case .told(let window, _), .seen(let window): window
    case .missed(let last, _): last
    }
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
  private static let toldWithin: Int64 = 1000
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
    if await watch.hasSeenOther { return .failure(.partEnded) }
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
  ) async throws -> Result<(processID: Int32, sighting: Sighting), StartFailure> {
    let mark = await watch.count
    switch try await start(launch) {
    case .failure(let failure): return .failure(failure)
    case .success(let processID):
      let sighting = try await sighting(from: mark, since: system.now(), until: isExpected)
      return .success((processID, sighting))
    }
  }

  func bringToFront(_ processID: Int32) async -> Bool {
    await mayAct(on: processID) && system.apps.bringToFront(processID)
  }

  func raiseOtherWindow(_ processID: Int32) async -> Bool {
    await mayAct(on: processID) && system.apps.raiseOtherWindow(processID)
  }

  private func mayAct(on processID: Int32) async -> Bool {
    let hasSeenOther = await watch.hasSeenOther
    return !hasSeenOther && system.guardian.mayRead(processID)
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

  func sighting(
    after act: () async throws -> Bool, until isExpected: (ShownWindow) -> Bool
  ) async throws -> Sighting? {
    try await system.pause(Self.settling)
    let mark = await watch.count
    guard try await act() else { return nil }
    return try await sighting(from: mark, since: system.now(), until: isExpected)
  }

  func change(
    _ name: String, by act: () async throws -> Bool, until isExpected: (ShownWindow) -> Bool
  ) async throws -> Change {
    switch try await sighting(after: act, until: isExpected) {
    case nil: return .failed("\(name): the app did not take the change")
    case .told(let window, let milliseconds): return .told(Told(window: window, milliseconds: milliseconds))
    case .seen: return .failed("\(name): not told within 1 s, only seen by looking")
    case .missed(_, let failure):
      return .failed("\(name): not seen\(failure.map { ", the last reading failed with \($0)" } ?? "")")
    }
  }

  private func sighting(
    from mark: Int, since start: Int64, until isExpected: (ShownWindow) -> Bool
  ) async throws -> Sighting {
    var last: Sight?
    repeat {
      if await watch.hasSeenOther { break }
      let isLate = system.now() - start > Self.toldWithin
      try await system.pause(.milliseconds(isLate ? 500 : 100))
      for sight in await watch.sights(from: mark) where sight.isTold {
        if let window = sight.window, isExpected(window), sight.reading.timed.at - start <= Self.toldWithin {
          return .told(window, milliseconds: max(0, sight.reading.timed.at - start))
        }
      }
      if system.now() - start > Self.toldWithin {
        let sight = await watch.look()
        if let window = sight.window, isExpected(window) { return .seen(window) }
        last = sight
      }
    } while system.now() - start < Self.patience
    return .missed(last: last?.window, failure: last?.reading.failure)
  }
}
