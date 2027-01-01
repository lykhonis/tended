import Foundation
import TrackerCore

enum CalendarDay {
  static func noon(of day: LocalDay) -> Date {
    Date(milliseconds: (DayInGMT.start(of: day) ?? 0) + DayInGMT.milliseconds / 2)
  }

  static func day(of noon: Date) -> LocalDay { ZoneHistory.day(at: noon.milliseconds, in: .gmt) }

  static func day(_ day: LocalDay, plus days: Int) -> LocalDay {
    let noon = noon(of: day).milliseconds + Int64(days) * DayInGMT.milliseconds
    return self.day(of: Date(milliseconds: noon))
  }
}
