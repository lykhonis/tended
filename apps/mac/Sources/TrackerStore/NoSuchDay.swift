import TrackerCore

/// The text is no day of the calendar as `YYYY-MM-DD`. It was not stored, because no row can be repaired later.
public struct NoSuchDay: Error, Equatable {
  public let text: String

  public init(text: String) {
    self.text = text
  }

  /// Throws for the first that is none.
  static func check(_ days: LocalDay...) throws {
    let zones = ZoneHistory(changes: [])
    // Days are compared as texts, and a year of five digits would come before this one.
    for day in days where day.count != 10 || zones.range(of: day).isEmpty { throw NoSuchDay(text: day) }
  }
}
