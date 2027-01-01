import Observation
import TrackerConfig

@MainActor @Observable
final class CaptureReviewModel {
  private(set) var isActing = false
  private var overview: ConfigOverview?
  private var isOpen = false
  private var openings = 0
  private var banner: Banner?
  private let config: ReportedConfig
  private let time: LocalTime

  init(config: ReportedConfig, time: LocalTime) {
    self.config = config
    self.time = time
  }

  var shown: CaptureReview? {
    overview.flatMap { CaptureReview($0, isOpen: isOpen, banner: banner, time: time) }
  }

  func took(_ overview: ConfigOverview) {
    self.overview = overview
    if overview.captureWidenings.isEmpty { close() }
  }

  func popoverClosed() { close() }

  func open() {
    guard shown != nil, !isOpen else { return }
    isOpen = true
    openings += 1
  }

  // Takes what was drawn at the press, or a change that came after it would count as seen.
  func confirm(_ drawn: CaptureReview) async {
    guard drawn.isOpen, !isActing else { return }
    isActing = true
    defer { isActing = false }
    banner = nil
    let opening = openings
    do {
      try await config.reviewCapture(through: drawn.lastVersion)
    } catch {
      guard isOpen, opening == openings else { return }
      banner = Banner(explanation: .of(error), isError: true)
    }
  }

  private func close() {
    isOpen = false
    banner = nil
  }
}

extension NoticeModel {
  var shownCaptureReview: CaptureReview? { line == .captureWidened ? captureReview.shown : nil }
}
