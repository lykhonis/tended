/// Spreads a whole number of units in proportion to weights, so that the parts are whole and add up exactly.
enum LargestRemainder {
  /// In the order of the weights. Each part is first the whole units of its exact one. Those left go, one each, to the
  /// parts that lost most, and of equal ones to the first. A weight of zero gets none.
  static func spread(_ units: Int64, over weights: [Int64]) -> [Int64] {
    let total = weights.reduce(0, +)
    guard total > 0 else { return weights.map { _ in 0 } }
    let exact = weights.map { (units * $0).quotientAndRemainder(dividingBy: total) }
    let left = units - exact.reduce(0) { $0 + $1.quotient }
    let byLoss = exact.enumerated().sorted {
      ($1.element.remainder, $0.offset) < ($0.element.remainder, $1.offset)
    }
    let raised = Set(byLoss.prefix(Int(left)).map(\.offset))
    return exact.enumerated().map { place, part in part.quotient + (raised.contains(place) ? 1 : 0) }
  }
}
