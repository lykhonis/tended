import SwiftUI
import TrackerCore

struct CalendarDayPicker: View {
  let title: String
  let day: LocalDay
  let latest: LocalDay
  let choose: (LocalDay) -> Void
  @Environment(\.calendar) private var viewersCalendar

  var body: some View {
    DatePicker(title, selection: noon, in: ...CalendarDay.noon(of: latest), displayedComponents: .date)
      .environment(\.timeZone, .gmt)
      .environment(\.calendar, viewersCalendar.replacing(timeZone: .gmt))
  }

  private var noon: Binding<Date> {
    Binding(get: { CalendarDay.noon(of: day) }, set: { choose(CalendarDay.day(of: $0)) })
  }
}
