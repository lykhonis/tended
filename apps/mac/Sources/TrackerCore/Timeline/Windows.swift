public struct WindowStretch: Sendable, Equatable, Codable {
  public let range: TimeRange
  public let observationID: String
  public let window: WindowFront
  public let shown: WindowFront
  public let decision: WindowDecision

  public init(
    range: TimeRange, observationID: String, window: WindowFront, shown: WindowFront, decision: WindowDecision
  ) {
    self.range = range
    self.observationID = observationID
    self.window = window
    self.shown = shown
    self.decision = decision
  }
}

extension WindowFront {
  public func displayed(under settings: CaptureSettings) -> WindowFront {
    displayed(by: WindowExclusions(settings))
  }

  fileprivate func displayed(by exclusions: WindowExclusions) -> WindowFront {
    guard case .shown(let window) = self else { return self }
    let parents = [window.webApp?.parent].compactMap(\.self)
    let hosts = [window.address?.host, window.webApp?.host].compactMap(\.self)
    let isExcluded = WindowPrivacy.isExcluded(app: window.app, parents: parents, hosts: hosts, by: exclusions)
    return isExcluded ? .withheld : self
  }
}

extension Timeline {
  public static func windows(
    observations: [Observation], coverage: [TimeRange], config: ConfigHistory, zones: ZoneHistory, range: TimeRange,
    now: Int64
  ) -> [WindowStretch] {
    let rows = observations.filter { $0.at <= now }.inOrder().compactMap(WindowRow.init)
    let exclusions = WindowExclusions(config.current.capture)
    var days = LocalDayLookup(zones: zones)
    return zip(rows, rows.dropFirst().map(\.at) + [.max]).flatMap { row, next -> [WindowStretch] in
      guard let runEnd = coverage.endOfAppRun(at: row.at),
        let visible = TimeRange(start: row.at, end: min(next, runEnd, now)).intersection(range)
      else { return [] }
      let shown = row.window.displayed(by: exclusions)
      return days.split(visible).map { part in
        WindowStretch(
          range: part.range, observationID: row.observationID, window: row.window, shown: shown,
          decision: config.decision(window: row.window, on: part.day))
      }
    }
  }
}

private struct WindowRow {
  let observationID: String
  let at: Int64
  let window: WindowFront

  init?(_ observation: Observation) {
    guard case .windowFront(let window) = observation.data else { return nil }
    observationID = observation.id
    at = observation.at
    self.window = window
  }
}
