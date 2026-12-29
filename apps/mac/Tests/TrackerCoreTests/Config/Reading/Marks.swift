/// Runs of combining marks that Swift has to sort before it can hash or compare them.
enum Marks {
  /// Both orders are the same text to Swift.
  static func alternating(_ count: Int, swapped: Bool = false) -> String {
    String(repeating: swapped ? "\u{316}\u{301}" : "\u{301}\u{316}", count: count / 2)
  }

  static func blocks(_ count: Int) -> String {
    String(repeating: "\u{301}", count: count / 2) + String(repeating: "\u{316}", count: count / 2)
  }
}
