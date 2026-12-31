import SwiftUI

enum DayLook {
  static let padding: CGFloat = 20
  static let title = Font.system(.title, design: .serif, weight: .medium)
  static let columnGap: CGFloat = 12
  static let labels: CGFloat = 190
  static let lengths: CGFloat = 64
  static let groupGap: CGFloat = 18
  static let rowGap: CGFloat = 4
  static let headingGap: CGFloat = 8
  static let rowPadding: CGFloat = 4
  static let cornerRadius: CGFloat = 6
  static let axis: CGFloat = 24
  static let lane: CGFloat = 16
  static let sessionLane: CGFloat = 12
  static let block: CGFloat = 10
  static let sessionBlock: CGFloat = 6
  static let track: CGFloat = 2
  static let shortestBlock: CGFloat = 2
  static let blockRadius: CGFloat = 2
  static let ring: CGFloat = 2
  static let chipPadding = EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8)
  static let bar: CGFloat = 32
  static let barGap: CGFloat = 10
  static let bannerPadding: CGFloat = 12
  static let popover = Look.Popover.width
  static let choices: CGFloat = 240
  static let largestChoices: CGFloat = 280
  static let choicePadding: CGFloat = 6
  static let agents = 0.5
  static let agentsWithContrast = 0.8
  static let selection = 0.28

  enum Symbol {
    static let before = "chevron.left"
    static let after = "chevron.right"
  }
}
