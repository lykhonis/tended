extension ReportSnapshot {
  /// Whether the day is one of the report's days, both ends included.
  public func covers(_ day: LocalDay) -> Bool {
    startDay <= day && day <= endDay
  }
}
