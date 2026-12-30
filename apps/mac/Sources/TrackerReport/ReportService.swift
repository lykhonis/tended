import TrackerCore

/// The report of one client, as it is shown and as it is saved.
public struct ClientReport: Sendable, Equatable {
  public let clientID: String
  public let content: ReportInput

  public init(clientID: String, content: ReportInput) {
    self.clientID = clientID
    self.content = content
  }
}

/// A saved report beside a later one.
public struct SnapshotComparison: Sendable, Equatable {
  public let snapshot: ReportSnapshot
  /// Of the days that both reports cover; empty when nothing changed.
  public let differences: [LineDifference]
}

public enum ReportError: Error, Equatable {
  case unknownClient(id: String)
  /// A day that does not exist, or an end before the start.
  case noSuchPeriod(startDay: LocalDay, endDay: LocalDay)
}

/// Makes the report of a client, saves it, and compares it with the ones saved before.
public struct ReportService: Sendable {
  private let calculation: any CalculationLoading
  private let snapshots: any SnapshotStoring

  public init(calculation: any CalculationLoading, snapshots: any SnapshotStoring) {
    self.calculation = calculation
    self.snapshots = snapshots
  }

  /// Both days are part of the period.
  public func report(clientID: String, startDay: LocalDay, endDay: LocalDay, now: Int64) throws -> ClientReport {
    let input = try calculation.calculationInput(
      range: try range(from: startDay, to: endDay, now: now), now: now, config: nil)
    guard let client = input.config.current.clients.first(where: { $0.id == clientID }) else {
      throw ReportError.unknownClient(id: clientID)
    }
    let result = Calculation.run(input)
    // A change of the time zone can put a part of another day between two of the period.
    let lines = result.lines.filter { $0.clientID == clientID && Self.isDay($0.day, from: startDay, to: endDay) }
    let unassigned = result.unassigned.filter { Self.isDay($0.day, from: startDay, to: endDay) }
    return ClientReport(
      clientID: clientID,
      content: ReportInput(
        clientName: client.name, startDay: startDay, endDay: endDay, lines: lines,
        total: Billing.totals(lines: lines).first, unassigned: UnassignedTime.total(unassigned),
        withheldTitles: Self.withheldTitles(result.sharedSessions, clientID: clientID),
        projectNames: Dictionary(client.projects.map { ($0.id, $0.name) }, uniquingKeysWith: { $1 })))
  }

  /// Saves the lines as they are shown, and calculates nothing again.
  public func save(_ report: ClientReport, at moment: Int64) throws {
    try snapshots.saveSnapshot(
      clientID: report.clientID, startDay: report.content.startDay, endDay: report.content.endDay,
      lines: report.content.lines, at: moment)
  }

  /// One for each saved report of the client with a day in common, in the order in which they were saved.
  public func comparisons(with report: ClientReport) throws -> [SnapshotComparison] {
    let (startDay, endDay) = (report.content.startDay, report.content.endDay)
    return try snapshots.snapshots(clientID: report.clientID, overlapping: (startDay, endDay)).map { snapshot in
      let before = snapshot.lines.filter { Self.isDay($0.day, from: startDay, to: endDay) }
      let after = report.content.lines.filter { Self.isDay($0.day, from: snapshot.startDay, to: snapshot.endDay) }
      return SnapshotComparison(snapshot: snapshot, differences: Billing.differences(before: before, after: after))
    }
  }

  /// Each title once.
  private static func withheldTitles(_ shared: [SharedSession], clientID: String) -> [String] {
    var known: Set<String> = []
    return shared.filter { $0.clientIDs.contains(clientID) }.compactMap(\.title)
      .filter { known.insert($0).inserted }
  }

  /// Both ends are part of the period.
  private static func isDay(_ day: LocalDay, from startDay: LocalDay, to endDay: LocalDay) -> Bool {
    startDay <= day && day <= endDay
  }

  /// From the first moment of the first day to the last of the last. Which moments those are depends on the time zones
  /// that were recorded, and every range is loaded with all of them.
  private func range(from startDay: LocalDay, to endDay: LocalDay, now: Int64) throws -> TimeRange {
    let facts = try calculation.calculationInput(range: TimeRange(start: now, end: now), now: now, config: nil)
    let zones = Facts.zones(observations: facts.observations)
    guard startDay <= endDay, let start = zones.range(of: startDay).first?.start,
      let end = zones.range(of: endDay).last?.end
    else { throw ReportError.noSuchPeriod(startDay: startDay, endDay: endDay) }
    return TimeRange(start: start, end: end)
  }
}
