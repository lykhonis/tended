/// A stretch in which the Mac was asleep.
struct Sleep {
  let range: TimeRange
  /// The sleep and what ended it.
  let evidence: [Observation]

  /// Takes the presence observations in their order, and gives the sleeps in order and without overlaps.
  ///
  /// A sleep ends at its wake. When the next sleep comes first, or nothing, the wake was lost, and the sleep ends at
  /// the next presence observation, which can be that next sleep.
  static func all(in presence: [Observation]) -> [Sleep] {
    var sleeps: [Sleep] = []
    var next: Observation?
    var wake: Observation?
    for observation in presence.reversed() {
      if observation.data == .systemWoke { wake = observation }
      if observation.data == .systemSlept {
        let ending = wake ?? next
        wake = nil
        let range = TimeRange(start: observation.at, end: ending?.at ?? .max)
        sleeps.append(Sleep(range: range, evidence: [observation, ending].compactMap(\.self)))
      }
      next = observation
    }
    return sleeps.reversed()
  }
}
