/// A calendar day where no clock ever changes, for work on days alone.
public enum DayInGMT {
  public static let milliseconds: Int64 = 86_400_000

  /// nil when the text is not a day.
  public static func start(of day: LocalDay) -> Int64? { ZoneHistory(changes: []).range(of: day).first?.start }
}
