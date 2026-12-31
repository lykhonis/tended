import TrackerCore

extension CalculationLoading {
  /// A day on which the time zone changed starts and ends elsewhere, and only what was recorded tells where.
  func calculationInput(
    expecting range: TimeRange, now: Int64, recorded: (CalculationInput) -> TimeRange
  ) throws -> CalculationInput {
    let input = try calculationInput(range: range, now: now, config: nil)
    let recorded = recorded(input)
    return recorded == range ? input : try calculationInput(range: recorded, now: now, config: nil)
  }
}
