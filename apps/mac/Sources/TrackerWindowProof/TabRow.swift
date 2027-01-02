import TrackerCore

struct TabRow {
  private static let readings = 100
  private static let quickReadings = readings - SlowShare.ofAHundred
  private static let quick: Int64 = 200
  private static let closings = 10
  private static let secondsForTheOwner = 60
  private static let namedErrors: Set<TabFailure> = [.noWindow, .changed]

  let parts: RowParts
  let route: TabRoute

  func run() async throws -> [PartResult] {
    var ownersLook = "The page was not opened, because the reading failed before"
    let reading = try await parts.part(route) { session in
      try await followEachChange(in: session)
      let times = try await session.checkTimes()
      switch route {
      case .accessibility:
        ownersLook = try await showAccessibilityModes(in: session)
        let sights = await session.unweighedSights()
        ownersLook += ". \(SlowShare.words(sights.count(where: \.isLate), of: sights.count))"
        return .passed("Each change of window, tab and page was read, and the private window was told. \(times)")
      case .appleEvents:
        let closings = try await closeWindowsWhileReading(in: session)
        return try await measure(session, "Each change was read with its title. \(times). \(closings)")
      }
    }
    guard route == .accessibility else { return [reading] }
    return [
      reading, PartResult(name: "Chrome's page of accessibility modes", outcome: .skipped, seen: ownersLook),
    ]
  }

  private func followEachChange(in session: ChromeSession) async throws {
    let (window, first) = try await session.show(
      "A new window", .page(ProofPages.first)
    ) {
      let window = try await session.make(.makeWindow(.normal))
      return (window, try await session.make(.makeTab(window: window, address: ProofPages.first.address)))
    }
    let second = try await session.show("A new tab", .page(ProofPages.second)) {
      try await session.make(.makeTab(window: window, address: ProofPages.second.address))
    }
    try await session.show("A change of tab", .page(ProofPages.first)) {
      try await session.drive(.show(tab: first, window: window))
    }
    try await session.show("A load", .page(ProofPages.slow)) {
      try await session.drive(.load(ProofPages.slow.address, tab: first, window: window))
    }
    let hidden = try await session.show("A private window", .withheld) {
      let hidden = try await session.make(.makeWindow(.incognito))
      _ = try await session.make(.makeTab(window: hidden, address: ProofPages.hidden.address))
      return hidden
    }
    try await session.show("The window behind it", .page(ProofPages.slow)) {
      try await session.drive(.closeWindow(hidden))
    }
    try await session.show("An excluded page", .withheld) {
      try await session.drive(.load(ProofPages.excluded.address, tab: first, window: window))
    }
    try await session.show("The other tab", .page(ProofPages.second)) {
      try await session.drive(.show(tab: second, window: window))
    }
  }

  private func showAccessibilityModes(in session: ChromeSession) async throws -> String {
    do {
      try await session.show(
        "Chrome's page", .accessibilityModes, passing: [.page(ProofPages.start)]
      ) {
        let window = try await session.make(.makeWindow(.normal))
        let tab = try await session.make(.makeTab(window: window, address: ProofPages.start.address))
        try await session.drive(.load(ProofPages.accessibilityModes, tab: tab, window: window))
      }
    } catch let stopped as PartStopped where stopped.cause != .wrongPage {
      return stopped.cause == .late
        ? "Whether the page was opened could not be read in time" : "The page was not opened. \(stopped.finding.seen)"
    }
    switch try await session.stand(.accessibilityModes, for: Self.secondsForTheOwner) {
    case .stood: return "The owner looks at the page"
    case .left: return "The page was opened and did not stay in front for the minute"
    case .unknown: return "The page was opened. Whether it stayed in front for the minute could not be read in time"
    }
  }

  private func closeWindowsWhileReading(in session: ChromeSession) async throws -> String {
    let watch = session.stage.watch
    let (front, behind) = (InFront.page(ProofPages.first), InFront.page(ProofPages.second))
    var failures: [TabFailure] = []
    for turn in 0..<Self.closings {
      let window = try await session.show("A window to close", front) {
        let window = try await session.make(.makeWindow(.normal))
        _ = try await session.make(.makeTab(window: window, address: ProofPages.first.address))
        return window
      }
      let mark = await watch.count
      _ = try await session.turn(turn) { try await session.drive(.closeWindow(window)) }
      let name = "The window behind one that closed"
      try await session.show(name, behind) {}
      failures += await watch.sights(from: mark).filter { !$0.isLate }.compactMap(\.reading.tabFailure)
    }
    guard failures.allSatisfy(Self.namedErrors.contains) else {
      throw PartStopped(
        .failed("Beside a window that closed, a reading ended with an error that the reader cannot name"))
    }
    if failures.isEmpty {
      return "Not tried: a window without tabs, and a reading that meets a window that closes"
    }
    return "\(failures.count) readings met a window that closed and named the error. Not tried: a window without tabs"
  }

  private func measure(_ session: ChromeSession, _ seen: String) async throws -> Finding {
    let watch = session.stage.watch
    let expected = InFront.page(ProofPages.second)
    try await session.show("The tab that is measured", expected) {}
    var measured: [Sight] = []
    for _ in 0..<Self.readings {
      measured.append(await watch.look())
      try await session.stage.system.pause(.milliseconds(50))
    }
    guard try await session.uncheckedSights().allSatisfy({ $0.isLate || session.isRead(expected)($0) }) else {
      return .failed("\(seen). A tab that did not change was not read")
    }
    let late = measured.count(where: \.isLate)
    let lateWords = SlowShare.words(late, of: Self.readings)
    guard late <= SlowShare.ofAHundred else {
      return .failed("\(seen). \(lateWords), and at most \(SlowShare.ofAHundred) may")
    }
    let times = measured.map { $0.isLate ? .max : $0.ended - $0.reading.timed.at }.sorted()
    let slowest = times[Self.quickReadings - 1]
    let found =
      "\(seen). \(Self.quickReadings) of \(Self.readings) readings took at most \(slowest) ms, and \(lateWords)"
    guard slowest < Self.quick else { return .failed("\(found). That is not under \(Self.quick) ms") }
    let part = await session.unweighedSights()
    let others = try SlowShare.check(
      part.count(where: \.isLate) - late, of: part.count - Self.readings, "other readings")
    return .passed("\(found). \(others)")
  }
}
