import AppKit
import SwiftUI
import TrackerCollect

enum ImportLook {
  static let height =
    Look.Session.closedRow + CGFloat(ImportProgress.mostRecent) * Look.Session.line + Look.Session.linesPadding
  static let gapBelow: CGFloat = 10
  static let buttonGap: CGFloat = 12
  static let bandPart: CGFloat = 0.4
  static let bandCrossing: CFTimeInterval = 1.8
  static let bandRates = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 30)

  enum Symbol {
    static let running = "clock.arrow.trianglehead.counterclockwise.rotate.90"
    static let finished = "checkmark"
  }

  static func change(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .smooth(duration: 0.3) }

  static func band() -> CAGradientLayer {
    let band = CAGradientLayer()
    band.colors = [NSColor.clear, .black, .clear].map(\.cgColor)
    (band.startPoint, band.endPoint) = (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5))
    return band
  }
}
