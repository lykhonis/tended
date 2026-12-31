import Foundation
import TrackerCore

struct LoadedDay: Sendable {
  private struct NotInTheZone: Error, LocalizedError {
    let errorDescription: String? = "The time zone left this day out."
  }

  let input: CalculationInput
  let sessions: [String: SessionInfo]
  let content: DayContent

  static func load(
    _ day: LocalDay, from calculation: any CalculationLoading, now: Int64, zone: TimeZone
  ) throws -> LoadedDay {
    let zones = ZoneHistory(identifier: zone.identifier)
    guard let expected = zones.range(from: day, to: day) else { throw NotInTheZone() }
    let input = try calculation.calculationInput(expecting: expected, now: now) {
      Facts.zones(observations: $0.observations).range(from: day, to: day) ?? expected
    }
    let result = Calculation.run(input)
    return LoadedDay(
      input: input, sessions: result.sessions.byID,
      content: DayContent(day: day, range: input.range, result: result, document: input.config.current))
  }
}
