/// Finds aliases. An alias is replaced by what it stands for before the tree is made, and keeps the place of its
/// anchor.
struct ConfigAliases {
  private struct Found {
    let value: ConfigTree
    let place: [String]
  }

  private(set) var issues: [FoundIssue] = []
  /// Keys count as scalars. A map begins at its first key, so collections are kept apart.
  private var scalarMarks: Set<SourceMark> = []
  private var collectionMarks: Set<SourceMark> = []

  /// Without recursion, so that no depth stops the app. What an alias stands for is not looked at again.
  init(in tree: ConfigTree) {
    var open = [Found(value: tree, place: [])]
    while let found = open.popLast() {
      switch found.value {
      case .scalar(_, _, let mark):
        _ = isFirst(mark, in: \.scalarMarks, place: found.place)
      case .list(let items, let mark):
        guard isFirst(mark, in: \.collectionMarks, place: found.place) else { continue }
        open += items.enumerated().reversed().map { Found(value: $1, place: found.place + [String($0)]) }
      case .map(let entries, let mark):
        guard isFirst(mark, in: \.collectionMarks, place: found.place) else { continue }
        open += entries.reversed().flatMap { entry in
          let place = found.place + [entry.key]
          let key = ConfigTree.scalar(entry.key, quoted: false, entry.keyMark)
          return [Found(value: entry.value, place: place), Found(value: key, place: place)]
        }
      }
    }
  }

  private mutating func isFirst(
    _ mark: SourceMark?, in marks: WritableKeyPath<Self, Set<SourceMark>>, place: [String]
  ) -> Bool {
    guard let mark, !self[keyPath: marks].insert(mark).inserted else { return true }
    issues.append(
      FoundIssue(
        code: .aliasNotAllowed, place: place, mark: mark,
        detail: "Anchors and aliases are not allowed. Write the value out in both places."))
    return false
  }
}
