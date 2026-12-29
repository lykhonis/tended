extension TargetSource {
  /// The pin or the correction that decided. A folder rule is no recorded fact.
  var evidence: [String] {
    switch self {
    case .correction(let id, _), .pin(let id): [id]
    case .folderRule, .none: []
    }
  }
}
