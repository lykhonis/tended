/// Everything one calculation reads.
public struct CalculationInput: Sendable, Equatable, Codable {
  public let observations: [Observation]
  public let imports: [ImportRecord]
  /// Those that overlap what is loaded.
  public let appRuns: [AppRun]
  public let corrections: [Correction]
  public let config: ConfigHistory
  /// What the result is asked for. More than that is loaded, because things outside can change what is inside.
  public let range: TimeRange
  public let now: Int64

  public init(
    observations: [Observation], imports: [ImportRecord], appRuns: [AppRun], corrections: [Correction],
    config: ConfigHistory, range: TimeRange, now: Int64
  ) {
    self.observations = observations
    self.imports = imports
    self.appRuns = appRuns
    self.corrections = corrections
    self.config = config
    self.range = range
    self.now = now
  }

  /// The same input with other values where one is given.
  public func replacing(
    observations: [Observation]? = nil, corrections: [Correction]? = nil, config: ConfigHistory? = nil,
    now: Int64? = nil
  ) -> CalculationInput {
    CalculationInput(
      observations: observations ?? self.observations, imports: imports, appRuns: appRuns,
      corrections: corrections ?? self.corrections, config: config ?? self.config, range: range, now: now ?? self.now)
  }
}
