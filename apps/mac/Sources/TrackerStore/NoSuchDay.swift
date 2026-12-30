import TrackerCore

/// The text is no day of the calendar as `YYYY-MM-DD`. It was not stored, because no row can be repaired later.
public struct NoSuchDay: Error, Equatable {
  public let text: String

  public init(text: String) {
    self.text = text
  }

  /// Throws for the first that is none.
  static func check(_ days: LocalDay...) throws {
    for day in days where !ZoneHistory.isDay(day) { throw NoSuchDay(text: day) }
  }
}
