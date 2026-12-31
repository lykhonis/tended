extension [String] {
  /// Each once, where it stands first.
  public var withoutRepeats: [String] {
    reduce(into: []) { kept, id in
      if !kept.contains(id) { kept.append(id) }
    }
  }
}
