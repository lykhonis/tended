import TrackerCollect

struct ImportLine: Equatable {
  enum Stage { case listing, reading, finished, failed }

  enum Action {
    case show, tryAgain

    var title: String {
      switch self {
      case .show: "Show"
      case .tryAgain: "Try again"
      }
    }
  }

  let stage: Stage
  let headline: String
  let count: String?
  let label: String?
  let timeLeft: String?
  let part: Double
  let lines: [ImportedLine]
  let action: Action?
  let isLow: Bool

  init(_ progress: ImportProgress, isLow: Bool, time: LocalTime) {
    let words = ImportWords(progress, locale: time.locale)
    (stage, action) =
      switch progress.phase {
      case .listing: (.listing, nil)
      case .reading: (.reading, nil)
      case .finished: (.finished, .show)
      case .failed: (.failed, .tryAgain)
      }
    headline = words.result ?? "Importing your history"
    (count, label, timeLeft) = (words.count, words.label, words.timeLeft)
    part = progress.sessionsTotal.map { $0 > 0 ? Double(progress.sessionsDone) / Double($0) : 0 } ?? 0
    lines = ImportedLine.all(progress.recent.prefix(ImportProgress.mostRecent), time: time)
    self.isLow = isLow
  }
}

struct ImportedLine: Equatable, Identifiable {
  struct ID: Hashable {
    let title: String
    let createdAt: Int64
    let copiesReadBefore: Int
  }

  let id: ID
  let title: String
  let day: String

  static func all(_ newestFirst: some BidirectionalCollection<ImportedSession>, time: LocalTime) -> [ImportedLine] {
    let oldestFirst = newestFirst.reversed().reduce(into: [ImportedLine]()) { lines, session in
      let title = SessionItem.title(session.title)
      let copies = lines.count { $0.title == title && $0.id.createdAt == session.createdAt }
      let id = ID(title: title, createdAt: session.createdAt, copiesReadBefore: copies)
      lines.append(ImportedLine(id: id, title: title, day: time.day(session.createdAt)))
    }
    return oldestFirst.reversed()
  }
}
