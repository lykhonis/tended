enum MenuBarMotion {
  struct Facts: Equatable {
    let indicator: RecordingIndicator
    let agentWorks: Bool
    let animates: Bool
    let reducesMotion: Bool
    let isPopoverOpen: Bool
    let showsDot: Bool

    static let atRest = Facts(
      indicator: .checking, agentWorks: false, animates: false, reducesMotion: false, isPopoverOpen: false,
      showsDot: false)
  }

  struct KeyFrame: Equatable {
    let degrees: Double
    let time: Double
  }

  static let readSpacing = Duration.seconds(2)
  static let rereadAfter = Duration.seconds(30)

  static let secondsPerTurn = 12.0
  static let secondsOfTheLastPiece = 0.4

  private static let marks = 12
  private static let degreesPerMark = 30.0
  private static let movingPartOfAMark = 0.28
  private static let framesPerMark = 8
  private static let framesOfTheLastPiece = 48
  private static let unseenDegrees = 0.5

  static func waitsForAgent(_ facts: Facts) -> Bool {
    facts.indicator == .recording && facts.animates && !facts.reducesMotion && !facts.isPopoverOpen
      && !facts.showsDot
  }

  static func moves(_ facts: Facts) -> Bool { waitsForAgent(facts) && facts.agentWorks }

  static let keyFrames =
    [KeyFrame(degrees: 0, time: 0)]
    + (0..<marks).flatMap { mark in
      let step = softStop(frames: framesPerMark).map { part in
        KeyFrame(
          degrees: (Double(mark) + part.turned) * degreesPerMark,
          time: (Double(mark) + movingPartOfAMark * part.time) / Double(marks))
      }
      let stand = KeyFrame(degrees: Double(mark + 1) * degreesPerMark, time: Double(mark + 1) / Double(marks))
      return step + [stand]
    }

  static func lastPiece(from shown: Double) -> [KeyFrame] {
    let start = shown < unseenDegrees ? 360 : shown
    return [KeyFrame(degrees: start, time: 0)]
      + softStop(frames: framesOfTheLastPiece).map { part in
        KeyFrame(degrees: start + part.turned * (360 - start), time: part.time)
      }
  }

  private static func softStop(frames: Int) -> [(turned: Double, time: Double)] {
    (1...frames).map { frame in
      let time = Double(frame) / Double(frames)
      let left = 1 - time
      return (1 - left * left * left, time)
    }
  }
}
