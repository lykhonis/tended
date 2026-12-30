import Foundation
import TrackerCollect

struct ImportWords: Equatable {
  let count: String?
  let label: String?
  let timeLeft: String?
  let result: String?

  init(_ progress: ImportProgress, locale: Locale) {
    func number(_ value: Int) -> String { value.formatted(.number.locale(locale)) }
    func sessions(_ count: Int) -> String { "\(number(count)) \(count == 1 ? "session" : "sessions")" }

    switch progress.phase {
    case .listing, .reading:
      count = progress.sessionsTotal.map { "\(number(progress.sessionsDone)) of \(sessions($0))" }
      label = count ?? "Listing sessions"
      timeLeft = progress.secondsLeft.map { seconds in
        seconds > 60 ? "About \(number(seconds / 60)) min left" : "Less than a minute left"
      }
      result = nil
    case .finished(let summary, _):
      (count, label, timeLeft) = (nil, nil, nil)
      result = "\(sessions(summary.sessionsStored)) imported"
    case .failed:
      (count, label, timeLeft) = (nil, nil, nil)
      result = "The import did not finish"
    }
  }
}
