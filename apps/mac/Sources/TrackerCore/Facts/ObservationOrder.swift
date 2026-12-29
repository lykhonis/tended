extension Sequence<Observation> {
  /// By time and then by identifier, so that facts of one millisecond always come in the same order.
  func inOrder() -> [Observation] {
    sorted { ($0.at, $0.id) < ($1.at, $1.id) }
  }
}
