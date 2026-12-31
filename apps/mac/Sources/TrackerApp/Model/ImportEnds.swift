import SwiftUI
import TrackerCollect

@MainActor
final class ImportEnds {
  private var told: ImportProgress?
  private let announce: (String) -> Void

  init(announce: @escaping (String) -> Void = { AccessibilityNotification.Announcement($0).post() }) {
    self.announce = announce
  }

  func tell(_ progress: ImportProgress?, locale: Locale) {
    guard let progress, progress != told, let result = ImportWords(progress, locale: locale).result else { return }
    told = progress
    announce(result)
  }
}
