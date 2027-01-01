import SwiftUI

/// Every measure and symbol of the interface.
enum Look {
  enum Popover {
    static let width: CGFloat = 340
    static let padding: CGFloat = 20
    static let spacing: CGFloat = 18
    static let lineGap: CGFloat = 2
    static let title = Font.system(.largeTitle, design: .serif, weight: .medium)
    static let wash: CGFloat = 260
  }

  enum Ribbon {
    static let bar: CGFloat = 2.5
    static let height: CGFloat = 20
    /// Of the bars that start a quarter of the day.
    static let tallHeight: CGFloat = 28
    static let marker: CGFloat = 4
    static let markerGap: CGFloat = 4
    static let labelGap: CGFloat = 5
  }

  /// The small sign of the recording state.
  enum Sign {
    static let bar: CGFloat = 4
    static let gap: CGFloat = 3
    static let height: CGFloat = 28
    static let lowHeight: CGFloat = 12
  }

  enum Session {
    static let width: CGFloat = Popover.width - 2 * Popover.padding
    static let closedRow: CGFloat = 58
    static let padding: CGFloat = 7
    static let gap: CGFloat = 8
    static let textGap: CGFloat = 1
    static let sign: CGFloat = 13
    static let smallSign: CGFloat = 9
    static let signGap: CGFloat = 2
    static let signWidth: CGFloat = 3 * Ribbon.bar + 2 * signGap
    static let signInset: CGFloat = 2
    static let lowBarPart: CGFloat = 0.4
    static let textIndent: CGFloat = signWidth + gap
    static let stroke: CGFloat = 6
    static let strokeWithoutWork: CGFloat = 2
    static let strokeGap: CGFloat = 6
    static let rail: CGFloat = 1
    static let fade: CGFloat = 32
    static let line: CGFloat = 20
    static let linesPadding: CGFloat = 4
    static let chevronOffset: CGFloat = 13
    static let cornerRadius: CGFloat = 8
    static let markOverhang: CGFloat = 15
  }

  /// A row that comes and goes above the sessions.
  enum Row {
    static let gapBelow: CGFloat = 10
    static let buttonGap: CGFloat = 12

    static func change(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .smooth(duration: 0.3) }
  }

  enum Settings {
    static let width: CGFloat = 480
    static let height: CGFloat = 260
    static let spacing: CGFloat = 10
    static let lineGap: CGFloat = 2
    static let gap: CGFloat = 14
    static let title = Font.system(.title2, design: .serif, weight: .medium)
  }

  enum Appearance {
    static let title = Font.system(.title3, design: .serif, weight: .medium)
    static let padding: CGFloat = 10
    static let spacing: CGFloat = 4
    static let gap: CGFloat = 10
    static let barHeight: CGFloat = 14
    static let cornerRadius: CGFloat = 9
    static let ring: CGFloat = 2
    static let focusedRing: CGFloat = 3
  }

  enum Plan {
    static let width: CGFloat = 400
    static let padding: CGFloat = 24
    static let spacing: CGFloat = 16
    static let listHeight: CGFloat = 200
    static let lineSpacing: CGFloat = 5
    static let indent: CGFloat = 16
  }

  enum Symbol {
    static let general = "gearshape"
    static let recordingPane = "record.circle"
    static let error = "exclamationmark.triangle"
    static let done = "checkmark.circle"
    static let dismiss = "xmark"
    static let open = "chevron.right"
  }

  /// Names of the images of the menu bar item, in `Symbols.xcassets`.
  enum MenuBarSymbol {
    static let checking = "MenuBarChecking"
    static let recording = "MenuBarRecording"
    static let ready = "MenuBarReady"
    static let notRecording = "MenuBarNotRecording"
  }

  static let untilNextFrame = Duration.milliseconds(16)

  /// Between two states of the same view.
  static func change(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .smooth(duration: 0.6) }
}
