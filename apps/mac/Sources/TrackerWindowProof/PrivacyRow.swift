import TrackerCore

struct PrivacyRow {
  private static let switches = 50
  private static let loads = 50
  private static let settling = Duration.milliseconds(200)
  private static let allowed = [ProofPages.first, ProofPages.slow, ProofPages.second]
  private static let excluded = [ProofPages.excluded, ProofPages.excludedSlow, ProofPages.excluded]

  let parts: RowParts
  let route: TabRoute
  let repeats: Repeats

  func run() async throws -> [PartResult] {
    let part = try await parts.part(route) { session in
      var count = TurnCount()
      let finding: Finding
      do {
        finding = .passed(try await prove(in: session, &count))
      } catch let stopped as PartStopped {
        finding = stopped.finding
      }
      return count.judge(finding)
    }
    return [part]
  }

  private func prove(in session: ChromeSession, _ count: inout TurnCount) async throws -> String {
    let hidden = try await session.show("The private window", .withheld) {
      let hidden = try await session.make(.makeWindow(.incognito))
      _ = try await session.make(.makeTab(window: hidden, address: ProofPages.hidden.address))
      return hidden
    }
    try await repeatLateTurns(of: "Switch", Self.switches) {
      try await switchWindow($0, named: $1, in: session, &count)
    }
    let (window, tab) = try await session.show(
      "The page to load from", .page(ProofPages.first), passing: [.page(ProofPages.start)]
    ) {
      try await session.drive(.closeWindow(hidden))
      let window = try await session.make(.makeWindow(.normal))
      return (window, try await session.make(.makeTab(window: window, address: ProofPages.first.address)))
    }
    try await repeatLateTurns(of: "Load", Self.loads) {
      try await load($0, named: $1, tab: tab, window: window, in: session, &count)
    }
    let title = try await titleOfUntitledPage(in: session, tab: tab, window: window)
    try await session.show("The source of an excluded page", .source) {
      try await session.drive(.load(ProofPages.excluded.source, tab: tab, window: window))
    }
    let sights = await session.stage.watch.sightsOfPart
    return [
      "Each of \(Self.switches) switches and \(Self.loads) loads was seen, and no row held a private or an excluded page",
      title, SlowShare.words(sights.count(where: \.isLate), of: sights.count),
    ].compactMap(\.self).joined(separator: ". ")
  }

  private func repeatLateTurns(
    of name: String, _ turns: Int, _ isDone: (_ turn: Int, _ name: String) async throws -> Bool
  ) async throws {
    var turn = 0
    while turn < turns {
      let name = "\(name) \(max(turn, 0) + 1) of \(turns)"
      if try await isDone(turn, name) {
        turn += 1
      } else {
        guard repeats.useOne() else { throw PartStopped(.failed("\(name): \(Seen.notInTime)")) }
        // A change can only be made again from what was in front before it.
        turn -= 1
      }
    }
  }

  private func switchWindow(
    _ number: Int, named name: String, in session: ChromeSession, _ count: inout TurnCount
  ) async throws -> Bool {
    let turn = try await session.turn(number, session.raiseOtherWindow)
    count.add(turn)
    if number.isMultiple(of: 2) { return try await isSeen(turn, name, .page(ProofPages.start), in: session) }
    return try await isWithheld(turn, name, after: "a switch to a private window", in: session)
  }

  private func load(
    _ number: Int, named name: String, tab: String, window: String, in session: ChromeSession,
    _ count: inout TurnCount
  ) async throws -> Bool {
    let page = Self.page(number)
    let settling = page.isSlow ? PageAnswer.slowness + Self.settling : Self.settling
    let turn = try await session.turn(number, settling: settling) {
      try await session.drive(.load(page.address, tab: tab, window: window))
    }
    count.add(turn)
    guard number.isMultiple(of: 2) else { return try await isSeen(turn, name, .page(page), in: session) }
    return try await isWithheld(turn, name, after: "the load of an excluded page", in: session)
  }

  private static func page(_ number: Int) -> ProofPage {
    (number.isMultiple(of: 2) ? excluded : allowed)[abs(number) / 2 % allowed.count]
  }

  private func isWithheld(
    _ turn: Turn, _ name: String, after change: String, in session: ChromeSession
  ) async throws -> Bool {
    try await session.checkPages(name, [.withheld])
    guard turn.after.allSatisfy({ $0.isLate || $0.isWithheld }) else {
      throw PartStopped(.failed("A reading after \(change) was not withheld"))
    }
    if turn.isInTime { session.hasArrived(at: .withheld) }
    return turn.isInTime
  }

  private func isSeen(
    _ turn: Turn, _ name: String, _ next: InFront, in session: ChromeSession
  ) async throws -> Bool {
    try await session.checkPages(name, [next])
    guard turn.isInTime else { return false }
    if turn.after.contains(where: session.isRead(next)) {
      session.hasArrived(at: next)
    } else {
      try await session.show(name, next) {}
    }
    return true
  }

  private func titleOfUntitledPage(in session: ChromeSession, tab: String, window: String) async throws -> String? {
    let untitled = InFront.page(ProofPages.untitled)
    try await session.show("The page without a title", untitled) {
      try await session.drive(.load(ProofPages.untitled.address, tab: tab, window: window))
    }
    let sight = await session.stage.watch.sightsOfPart.last(where: session.isRead(untitled))
    return sight?.titleThatChromeGave.map {
      $0.isEmpty
        ? "A page without a title had none" : "A page without a title had a part of its address as its title"
    }
  }
}
