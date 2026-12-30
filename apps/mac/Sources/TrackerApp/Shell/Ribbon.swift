import TrackerCore

/// The recorded activity of today, ready to be drawn.
struct Ribbon: Equatable {
  /// From 0, at rest, to 1 for each half hour.
  let bars: [Double]
  /// The bar of the half hour that runs now.
  let current: Int?
  /// The hours below the ribbon, evenly spaced over the day.
  let labels: [String]
  /// All of it in words.
  let sentence: String

  /// One minute is already seen, and half an hour of input is full.
  private static let faintest = 0.3
  private static let fullMinutes = 30.0

  static func resting(time: LocalTime = LocalTime()) -> Ribbon {
    Ribbon(
      bars: Array(repeating: 0, count: ActivityDay.halfHours), current: nil, labels: labels(time),
      sentence: "The activity of today is not known yet")
  }

  private init(bars: [Double], current: Int?, labels: [String], sentence: String) {
    self.bars = bars
    self.current = current
    self.labels = labels
    self.sentence = sentence
  }

  init(_ activity: DayActivity, current: Int?, time: LocalTime) {
    self.init(
      bars: Self.bars(activity), current: current, labels: Self.labels(time),
      sentence: Self.sentence(activity, time))
  }

  static func bars(_ activity: DayActivity) -> [Double] { activity.minutes.map(strength) }

  private static func strength(_ minutes: Int) -> Double {
    minutes == 0 ? 0 : faintest + (1 - faintest) * min(1, Double(minutes) / fullMinutes)
  }

  private static func labels(_ time: LocalTime) -> [String] { [0, 6, 12, 18, 24].map(time.hour) }

  private static func sentence(_ activity: DayActivity, _ time: LocalTime) -> String {
    guard let first = activity.firstAt, let last = activity.lastAt else { return "No recorded activity today" }
    let minutes =
      "\(activity.total.formatted(.number.locale(time.locale))) active "
      + (activity.total == 1 ? "minute" : "minutes")
    let span = first == last ? "at \(time.time(first))" : "from \(time.time(first)) to \(time.time(last))"
    return "Recorded activity today \(span), \(minutes)"
  }
}
