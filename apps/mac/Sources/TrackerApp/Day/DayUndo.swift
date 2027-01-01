import TrackerCore

enum DayUndo: Equatable, Identifiable {
  case session(AssignEffect.Asked)
  case range(Correction)

  var id: String {
    switch self {
    case .session(let asked): asked.correction.id
    case .range(let correction): correction.id
    }
  }
}
