import Foundation

extension Calendar {
  public func replacing(timeZone: TimeZone) -> Calendar {
    var calendar = self
    calendar.timeZone = timeZone
    return calendar
  }
}
