import TrackerConfig
import TrackerCore

struct CaptureReview: Equatable {
  struct Line: Equatable {
    let words: String
    let time: String
  }

  let lines: [Line]
  let lastVersion: Int
  let isOpen: Bool
  var banner: Banner?

  var count: String? { lines.count > 1 ? "\(lines.count.formatted()) changes" : nil }
}

extension CaptureReview {
  init?(_ overview: ConfigOverview, isOpen: Bool, banner: Banner?, time: LocalTime) {
    let widenings = overview.captureWidenings
    guard let lastVersion = widenings.map(\.version).max() else { return nil }
    self.init(
      lines: widenings.map { Line(words: Self.words($0.kind), time: time.dayAndTime($0.acceptedAt)) },
      lastVersion: lastVersion, isOpen: isOpen, banner: banner)
  }

  private static func words(_ kind: CaptureWideningKind) -> String {
    switch kind {
    case .source(.windows): "Windows: switched on"
    case .source(.chromeTabs): "Chrome tabs: switched on"
    case .app(let name), .site(let name): "\(name): no longer excluded"
    }
  }
}
