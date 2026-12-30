import Foundation
import TrackerCollect

struct ImportWords: Equatable {
  static let listing = "Listing sessions"

  let count: String?
  let label: String?
  let timeLeft: String?
  let result: String?

  init(_ progress: ImportProgress, locale: Locale) {
    func number(_ value: Int) -> String { value.formatted(.number.locale(locale)) }

    switch progress.phase {
    case .listing, .reading:
      count = progress.sessionsTotal.map { "\(number(progress.sessionsDone)) of \(Self.sessions($0, locale: locale))" }
      label = count ?? Self.listing
      timeLeft = progress.secondsLeft.map { seconds in
        seconds > 60 ? "About \(number(seconds / 60)) min left" : "Less than a minute left"
      }
      result = nil
    case .finished(let summary, _):
      (count, label, timeLeft) = (nil, nil, nil)
      result = Self.imported(summary.sessionsStored, locale: locale)
    case .failed:
      (count, label, timeLeft) = (nil, nil, nil)
      result = "The import did not finish"
    }
  }

  static func imported(_ count: Int, locale: Locale) -> String { "\(sessions(count, locale: locale)) imported" }

  private static func sessions(_ count: Int, locale: Locale) -> String {
    "\(count.formatted(.number.locale(locale))) \(count == 1 ? "session" : "sessions")"
  }
}
