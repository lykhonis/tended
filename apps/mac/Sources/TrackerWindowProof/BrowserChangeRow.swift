import Foundation
import TrackerCore

struct BrowserChangeRow {
  private static let rounds = 5
  private static let seconds = 60
  private static let mostReadLater = 1

  let parts: RowParts
  let route: TabRoute

  func run() async throws -> [PartResult] {
    let part = try await parts.part(route) { session in
      let (window, first, second) = try await session.show(
        "The pages to change between", .page(ProofPages.second), passing: [.page(ProofPages.first)]
      ) {
        let window = try await session.make(.makeWindow(.normal))
        let first = try await session.make(.makeTab(window: window, address: ProofPages.first.address))
        return (window, first, try await session.make(.makeTab(window: window, address: ProofPages.second.address)))
      }
      var times: [Int64?] = []
      for _ in 0..<Self.rounds {
        for (tab, page) in [(first, ProofPages.first), (second, ProofPages.second)] {
          times.append(
            try await time(
              of: "a change of tab", to: page, by: .show(tab: tab, window: window), in: session))
        }
      }
      for page in [ProofPages.start, ProofPages.first, ProofPages.start, ProofPages.first] {
        times.append(
          try await time(
            of: "a load", to: page, by: .load(page.address, tab: second, window: window), in: session))
      }
      let changes = try Self.check(times)
      try await session.show(
        "A page that changes its address and keeps its title", .page(ProofPages.sameLater),
        passing: [.page(ProofPages.same)]
      ) {
        try await session.drive(.load(ProofPages.same.address, tab: second, window: window))
      }
      let cost = try await costOfAChangingTitle(in: session, tab: second, window: window)
      return .passed("\(changes). \(cost)")
    }
    return [part]
  }

  private static func check(_ times: [Int64?]) throws -> String {
    let read = times.compactMap(\.self)
    let within = read.max().map { "\($0) ms" } ?? "\(Seen.toldWithin / 1000) s"
    let told = "\(read.count) of \(times.count) changes were told and read within \(within)"
    let later = times.count - read.count
    if later == 0 { return told }
    let words = "\(told), and \(later) told and only read by a later look"
    guard later <= mostReadLater else { throw PartStopped(.failed("\(words), where at most \(mostReadLater) may be")) }
    return words
  }

  private func time(
    of change: String, to page: ProofPage, by command: ChromeCommand,
    in session: ChromeSession
  ) async throws -> Int64? {
    let time = try await session.timeUntilTold("The page after \(change)", .page(page)) {
      try await session.drive(command)
    }
    if route.givesTitles { try await session.show("The title after \(change)", .page(page)) {} }
    return time
  }

  private func costOfAChangingTitle(in session: ChromeSession, tab: String, window: String) async throws -> String {
    let changing = InFront.page(ProofPages.changing)
    try await session.show("The page whose title keeps changing", changing) {
      try await session.drive(.load(ProofPages.changing.address, tab: tab, window: window))
    }
    let others = await session.unweighedSights()
    let system = session.stage.system
    let start = system.now()
    let startLoad = system.processorSeconds()
    let standing = try await session.stand(changing, for: Self.seconds)
    let minutes = Double(system.now() - start) / 60_000
    let load = (system.processorSeconds() - startLoad) / (minutes * 60)
    let sights: [Sight]
    switch standing {
    case .stood(let seen): sights = seen
    case .left:
      throw PartStopped(.failed("The page whose title keeps changing did not stay in front for the minute"))
    case .unknown: throw PartStopped(.failed("The page whose title keeps changing: \(Seen.notInTime)"))
    }
    let times = try await session.checkTimes("readings in that minute")
    let told = sights.count(where: \.isTold)
    guard told > 0 else { throw PartStopped(.failed("No change of title was told")) }
    guard !route.givesTitles || Set(sights.compactMap(\.window?.title)).count > 1 else {
      throw PartStopped(.failed("The title did not change in the minute"))
    }
    let perMinute = String(format: "%.0f", Double(told) / minutes)
    let percent = String(format: "%.2f%%", load * 100)
    return "With a title that keeps changing: \(perMinute) readings a minute that a notification led to, "
      + "where notifications during a reading share the next one, and \(percent) of one core. \(times). "
      + SlowShare.words(others.count(where: \.isLate), of: others.count, "other readings")
  }
}
