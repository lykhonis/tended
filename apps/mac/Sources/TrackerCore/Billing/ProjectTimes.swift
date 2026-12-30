import Foundation

/// The time of one client on one day, by project, in whole milliseconds.
struct ProjectTimes {
  let attention: [Int64]
  let attendedWait: [Int64]
  let agent: [Int64]
  let estimatedAttention: [Int64]
  let estimatedAgent: [Int64]

  /// In the order of `projectIDs`, which are all that the segments name.
  init(of segments: [ClockSegment], projectIDs: [String?]) {
    let attended = segments.filter { $0.category != .agent }
    let agent = segments.filter { $0.category == .agent }
    let isEstimated = { (segment: ClockSegment) in segment.basis == .estimated }
    attention = Self.split(attended, projectIDs)
    attendedWait = Self.split(attended.filter { $0.category == .attendedWait }, projectIDs)
    self.agent = Self.split(agent, projectIDs)
    estimatedAttention = Self.split(attended.filter(isEstimated), projectIDs)
    estimatedAgent = Self.split(agent.filter(isEstimated), projectIDs)
  }

  /// Shared parts of a millisecond are added up exactly and only then made whole, at the bounds between one project and
  /// the next. So the projects together have exactly the time of the segments, and a time that divides evenly does.
  private static func split(_ segments: [ClockSegment], _ projectIDs: [String?]) -> [Int64] {
    var exact: [String?: Decimal] = [:]
    for segment in segments {
      let length = Decimal(segment.range.end - segment.range.start)
      for part in segment.projectShares { exact[part.projectID, default: 0] += length * part.share }
    }
    var total = Decimal(0)
    var given: Int64 = 0
    return projectIDs.map { projectID in
      total += exact[projectID] ?? 0
      let bound = NSDecimalNumber(decimal: total.rounded(toDecimals: 0)).int64Value
      defer { given = bound }
      return bound - given
    }
  }
}
