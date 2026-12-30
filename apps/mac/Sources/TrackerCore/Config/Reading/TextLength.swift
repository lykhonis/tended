extension String {
  /// Whether it has more Unicode scalars than `limit`. To hash, compare or fold a text, Swift sorts each run of combining
  /// marks in a time that grows with the square of its length, so a text from outside is first held against a limit.
  func isLonger(than limit: Int) -> Bool {
    !unicodeScalars.dropFirst(limit).isEmpty
  }

  /// The whole characters at its start that have at most `limit` Unicode scalars together. Empty when the first alone
  /// has more.
  func shortened(to limit: Int) -> String {
    var left = limit
    return String(
      prefix { character in
        left -= character.unicodeScalars.count
        return left >= 0
      })
  }
}

extension ConfigTreeEntry {
  func isLonger(thanEvery keys: [ConfigKey]) -> Bool {
    key.isLonger(than: keys.map(\.name.unicodeScalars.count).max() ?? 0)
  }

  func has(_ known: ConfigKey) -> Bool {
    !isLonger(thanEvery: [known]) && key == known.name
  }
}
