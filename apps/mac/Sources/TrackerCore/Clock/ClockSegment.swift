import Foundation

/// The texts are those of saved reports, so they never change.
public enum ClockCategory: String, Sendable, Equatable, Codable {
  case attention = "attention"
  case attendedWait = "attendedWait"
  case agent = "agent"
}

/// The part of a segment that belongs to one project of the client.
public struct ProjectShare: Sendable, Equatable, Codable {
  /// The keys of saved reports. A saved report is never rewritten, so they never change.
  private enum CodingKeys: String, CodingKey {
    case projectID = "projectID"
    case share = "share"
    case sessionIDs = "sessionIDs"
  }

  /// nil: the client without a project.
  public let projectID: String?
  /// The shares of a segment sum to 1.
  public let share: Decimal
  /// The sessions of the project in the segment, ordered by identifier; empty where a pin or a correction of a time
  /// range gave the client.
  public let sessionIDs: [String]

  public init(projectID: String?, share: Decimal, sessionIDs: [String]) {
    self.projectID = projectID
    self.share = share
    self.sessionIDs = sessionIDs
  }

  /// Every key is needed: a missing one is an error, never a missing value.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    projectID = try container.decode(String?.self, forKey: .projectID)
    share = try container.decode(Decimal.self, forKey: .share)
    sessionIDs = try container.decode([String].self, forKey: .sessionIDs)
  }

  /// A missing value is written as null.
  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(projectID, forKey: .projectID)
    try container.encode(share, forKey: .share)
    try container.encode(sessionIDs, forKey: .sessionIDs)
  }
}

/// A stretch on the billable clock of one client. It lies within one local day.
public struct ClockSegment: Sendable, Equatable, Codable {
  /// The keys of saved reports. A saved report is never rewritten, so they never change.
  private enum CodingKeys: String, CodingKey {
    case range = "range"
    case clientID = "clientID"
    case category = "category"
    case projectShares = "projectShares"
    case basis = "basis"
    case evidence = "evidence"
  }

  public let range: TimeRange
  public let clientID: String
  public let category: ClockCategory
  public let projectShares: [ProjectShare]
  public let basis: Basis
  /// The observations and corrections it came from.
  public let evidence: [String]

  public init(
    range: TimeRange, clientID: String, category: ClockCategory, projectShares: [ProjectShare], basis: Basis,
    evidence: [String]
  ) {
    self.range = range
    self.clientID = clientID
    self.category = category
    self.projectShares = projectShares
    self.basis = basis
    self.evidence = evidence
  }
}

extension [ClockSegment] {
  /// By their start, and those that start together by their client.
  func inOrder() -> [ClockSegment] {
    sorted { ($0.range.start, $0.clientID) < ($1.range.start, $1.clientID) }
  }
}

extension String? {
  /// The order of projects, in which none comes first.
  static func isOrderedBefore(_ left: String?, _ right: String?) -> Bool {
    guard let right else { return false }
    return left.map { $0 < right } ?? true
  }
}
