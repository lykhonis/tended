public struct DayFigures: Sendable, Equatable {
  public let day: LocalDay
  public let bounds: TimeRange
  public let totals: [ClientTotal]
  public let places: [UnassignedPlace]
  public let withoutClient: UnassignedTime

  public init(ofNowIn input: CalculationInput, result: CalculationResult) {
    let (today, bounds) = Self.dayOfNow(in: input)
    day = today
    self.bounds = bounds
    totals = Billing.totals(lines: result.lines.filter { $0.day == today })
    places = result.places.filter { $0.day == today }.flatMap(\.places)
    withoutClient = .total(result.unassigned.filter { $0.day == today })
  }

  public static func dayOfNow(in input: CalculationInput) -> (day: LocalDay, bounds: TimeRange) {
    let zones = Facts.zones(observations: input.observations)
    let today = zones.day(at: input.now)
    return (today, zones.range(from: today, to: today) ?? input.range)
  }

  public func isSameDay(at moment: Int64) -> Bool { bounds.contains(moment) }
}
