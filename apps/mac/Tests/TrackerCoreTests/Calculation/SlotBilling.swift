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
    /// In ten-thousandths of an hour.
    let attentionHours: Int
    let agentHours: Int
  }

  static let parts = 6
  private static let hour = 3_600_000 * parts

  let day: AttentionDay
  private(set) var times: [Key: Time] = [:]
  private(set) var unassigned = (attention: 0, agent: 0)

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
      if owner?.target == .unassigned { unassigned.attention += slot / Self.parts }
      if runs.contains(where: { $0.target == .unassigned }) { unassigned.agent += slot / Self.parts }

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

  func line(_ key: Key) -> Line {
    let time = times[key] ?? Time()
    let terms = terms(key.client, key.day)
    let total = rounded(time.attention + time.agent, terms)
    let attention = rounded(time.attention, terms)
    return Line(
      time: time, attentionMinor: terms.rate.map { minor(attention, $0) },
      agentMinor: terms.agentRate.map { minor(total - attention, $0) }, attentionHours: hours(attention),
      agentHours: hours(total - attention))
  }

  /// Found by trying one multiple after the other.
  private func rounded(_ time: Int, _ terms: ResolvedTerms) -> Int {
    let step = terms.roundingMode == .none ? Self.hour / 100 : terms.roundingStepMinutes * Self.hour / 60
    var multiple = 0
    while multiple + step <= time { multiple += step }
    let rest = time - multiple
    switch terms.roundingMode {
    case .up: return rest > 0 ? multiple + step : multiple
    case .nearest, .none: return rest >= step - rest ? multiple + step : multiple
    }
  }

  private func hours(_ time: Int) -> Int { (time * 10_000 * 2 + Self.hour) / (2 * Self.hour) }

  /// The amount in the smallest unit of the currency, from the rate in ten-thousandths.
  private func minor(_ time: Int, _ rate: Rate) -> Int {
    let units = Int128(Self.whole(rate.perHour * 10_000)) * Int128(time) * Int128(Self.unitsPerWhole(rate.currency))
    let divisor = Int128(Self.hour) * 10_000
    return Int((units * 2 + divisor) / (divisor * 2))
  }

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
