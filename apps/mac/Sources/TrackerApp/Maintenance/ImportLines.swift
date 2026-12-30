import Foundation
import TrackerCollect
import TrackerCore

struct RunningImport: Equatable {
  let label: String
  let timeLeft: String?
  let done: Int
  let total: Int?
}

extension RunningImport {
  static let listing = RunningImport(label: ImportWords.listing, timeLeft: nil, done: 0, total: nil)

  init?(_ progress: ImportProgress, locale: Locale) {
    let words = ImportWords(progress, locale: locale)
    guard let label = words.label else { return nil }
    self.init(label: label, timeLeft: words.timeLeft, done: progress.sessionsDone, total: progress.sessionsTotal)
  }
}

struct SkippedSessions: Equatable, Identifiable {
  let reason: String
  let count: String

  var id: String { reason }

  static func all(_ skipped: [ImportSkipReason: Int], locale: Locale) -> [SkippedSessions] {
    ImportSkipReason.allCases.compactMap { reason in
      guard let count = skipped[reason], count > 0 else { return nil }
      return SkippedSessions(reason: text(reason), count: count.formatted(.number.locale(locale)))
    }
  }

  private static func text(_ reason: ImportSkipReason) -> String {
    switch reason {
    case .commandFailed: "opencode could not give them."
    case .unexpectedOutput: Explanation.of(OpencodeError.unexpectedOutput).text
    }
  }
}

struct LastImport: Equatable {
  let result: String
  let days: String
  let skipped: [SkippedSessions]
}

extension LastImport {
  init(_ record: ImportRecord, latest: ImportProgress?, time: LocalTime) {
    let first = time.day(record.range.start)
    let last = time.day(record.range.end - 1)
    days = first == last ? first : "\(first) – \(last)"
    result = ImportWords.imported(record.sessionIDs.count, locale: time.locale)
    if case .finished(let latest, _) = latest?.phase, latest.range == record.range {
      skipped = SkippedSessions.all(latest.skipped, locale: time.locale)
    } else {
      skipped = []
    }
  }
}

extension ImportFailure {
  var reason: String {
    switch self {
    case .nothingToCover: "These days are still to come."
    case .opencodeFailed: "opencode did not list its sessions."
    case .storeFailed: "The sessions could not be stored."
    case .stopped: "It was stopped."
    }
  }
}
