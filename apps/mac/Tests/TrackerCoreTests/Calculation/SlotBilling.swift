import Foundation
import TrackerCore

/// The clock, the lines and the totals counted slot by slot, in whole numbers and without anything of the calculation
/// but the runs and the terms of a day.
struct SlotBilling {
  struct Key: Hashable, Comparable {
    let day: LocalDay
    let client: String
    let project: String?

    static func < (left: Key, right: Key) -> Bool {
      // No project comes first.
      (left.day, left.client, left.project.map { "1" + $0 } ?? "0")
        < (right.day, right.client, right.project.map { "1" + $0 } ?? "0")
    }
  }

  /// Time in sixths of a millisecond, so that a half and a third of a slot are whole.
  struct Time: Equatable {
    var attention = 0
    var wait = 0
    var agent = 0
    var estimatedAttention = 0
    var estimatedAgent = 0
  }

  struct Line: Equatable {
    let time: Time
    let attentionMinor: Int?
    let agentMinor: Int?
    /// In hundredths of an hour.
    let attentionHours: Int
    let agentHours: Int

    var hasRow: Bool { attentionHours + agentHours > 0 }
  }

  static let parts = 6

  let day: AttentionDay
  private(set) var times: [Key: Time] = [:]
  /// In milliseconds. A day without such time is not in it.
  private(set) var unassigned: [LocalDay: (attention: Int, agent: Int)] = [:]

  init(_ day: AttentionDay, in range: TimeRange) {
    self.day = day
    let slot = Int(RandomAttention.slot) * Self.parts
    let results = SlotCount(day).results()
    let clients = ["client-a", "client-b", "client-c"]
    for moment in stride(from: range.start, to: min(range.end, day.now), by: Int(RandomAttention.slot)) {
      let localDay = day.zones.day(at: moment)
      let isRunning = day.coverage.contains { $0.start <= moment && moment < $0.end }
      let runs = day.runs.filter { !$0.automation && $0.range.start <= moment && moment < $0.range.end }
      let owner = results[moment]
      if owner?.target == .unassigned {
        unassigned[localDay, default: (0, 0)].attention += slot / Self.parts
      }
      if runs.contains(where: { $0.target == .unassigned }) {
        unassigned[localDay, default: (0, 0)].agent += slot / Self.parts
      }

      for client in clients {
        let terms = terms(client, localDay)
        if let owner, case .client(client, let project) = owner.target,
          owner.kind == .active || (owner.kind == .attendedWait && terms.attendedWaitBilled)
        {
          let key = Key(day: localDay, client: client, project: project)
          times[key, default: Time()].attention += slot
          if owner.kind == .attendedWait { times[key, default: Time()].wait += slot }
          if owner.basis == .estimated { times[key, default: Time()].estimatedAttention += slot }
          continue
        }
        guard terms.agentBilled else { continue }
        var projects: Set<String?> = []
        for run in runs {
          if case .client(client, let project) = run.target { projects.insert(project) }
        }
        for project in projects {
          let key = Key(day: localDay, client: client, project: project)
          times[key, default: Time()].agent += slot / projects.count
          if !isRunning { times[key, default: Time()].estimatedAgent += slot / projects.count }
        }
      }
    }
  }

  func terms(_ client: String, _ localDay: LocalDay) -> ResolvedTerms {
    day.config.terms.value(clientID: client, on: localDay, settings: day.config.settings.value(on: localDay))
  }

  /// The day of the client is rounded, and the line has its part of it.
  func line(_ key: Key) -> Line {
    let terms = terms(key.client, key.day)
    let lines = times.keys.filter { $0.day == key.day && $0.client == key.client }.sorted()
    guard let place = lines.firstIndex(of: key) else { preconditionFailure("no such line: \(key)") }
    let hours = CountedHours(
      attention: Self.milliseconds(lines.map { times[$0]?.attention ?? 0 }),
      agent: Self.milliseconds(lines.map { times[$0]?.agent ?? 0 }), terms)
    return Line(
      time: times[key] ?? Time(),
      attentionMinor: terms.rate.map { CountedHours.minor(hours.attention[place], $0) },
      agentMinor: terms.agentRate.map { CountedHours.minor(hours.agent[place], $0) },
      attentionHours: hours.attention[place], agentHours: hours.agent[place])
  }

  /// Whole at the bounds between one line and the next, halves up, so that together they are the time of the day.
  private static func milliseconds(_ times: [Int]) -> [Int] {
    var (sum, given) = (0, 0)
    return times.map { time in
      sum += time
      let bound = (sum + parts / 2) / parts
      defer { given = bound }
      return bound - given
    }
  }
}

/// The hours of the lines of one day, in hundredths, counted in whole numbers.
struct CountedHours {
  private static let hour = 3_600_000

  let attention: [Int]
  let agent: [Int]

  /// The times of the lines are in milliseconds.
  init(attention: [Int], agent: [Int], _ terms: ResolvedTerms) {
    let attended = attention.reduce(0, +)
    let own = Self.hundredths(Self.rounded(attended, terms))
    let all = Self.hundredths(Self.rounded(attended + agent.reduce(0, +), terms))
    self.attention = Self.spread(own, attention)
    self.agent = Self.spread(all - own, agent)
  }

  /// Found by trying one multiple after the other.
  private static func rounded(_ time: Int, _ terms: ResolvedTerms) -> Int {
    let step = terms.roundingMode == .none ? hour / 100 : terms.roundingStepMinutes * hour / 60
    var multiple = 0
    while multiple + step <= time { multiple += step }
    let rest = time - multiple
    switch terms.roundingMode {
    case .up: return rest > 0 ? multiple + step : multiple
    case .nearest, .none: return rest >= step - rest ? multiple + step : multiple
    }
  }

  private static func hundredths(_ time: Int) -> Int { (time * 200 + hour) / (2 * hour) }

  /// One hundredth after the other, each to the first of the lines that miss most of their exact part.
  private static func spread(_ hundredths: Int, _ times: [Int]) -> [Int] {
    let total = times.reduce(0, +)
    guard total > 0 else { return times.map { _ in 0 } }
    var given = times.map { hundredths * $0 / total }
    while given.reduce(0, +) < hundredths {
      let missing = zip(times, given).map { hundredths * $0 - $1 * total }
      guard let most = missing.max(), let place = missing.firstIndex(of: most) else { break }
      given[place] += 1
    }
    return given
  }

  /// The amount in the smallest unit of the currency, from the rate in ten-thousandths.
  static func minor(_ hundredths: Int, _ rate: Rate) -> Int {
    let units =
      Int128(SlotBilling.whole(rate.perHour * 10_000)) * Int128(hundredths)
      * Int128(SlotBilling.unitsPerWhole(rate.currency))
    return Int((units * 2 + 1_000_000) / 2_000_000)
  }
}

extension SlotBilling {
  static func unitsPerWhole(_ currency: String) -> Int {
    switch currency {
    case "JPY": 1
    case "KWD": 1000
    default: 100
    }
  }

  static func whole(_ value: Decimal) -> Int {
    guard let whole = Int(value.description) else { preconditionFailure("not a whole number: \(value)") }
    return whole
  }
}
