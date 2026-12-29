import Foundation

/// The control characters, line breaks included, those that change the direction of text, and those that nobody sees.
/// With them, a name or a path can look like another one. The joiners U+200C and U+200D and the tag characters are not
/// among them, because some scripts and emoji need them.
enum RefusedCharacters {
  private static let ranges: [ClosedRange<UInt32>] = [
    0x0000...0x001F, 0x007F...0x009F, 0x00AD...0x00AD, 0x061C...0x061C, 0x200B...0x200B, 0x200E...0x200F,
    0x2028...0x202E, 0x2066...0x2069, 0xFEFF...0xFEFF,
  ]

  /// What they are, to follow "no".
  static let description = "control, direction or invisible characters"

  /// For the inside of a character class in a regular expression.
  static let pattern = ranges.map { code($0.lowerBound) + "-" + code($0.upperBound) }.joined()

  static func contains(_ scalar: Unicode.Scalar) -> Bool {
    ranges.contains { $0.contains(scalar.value) }
  }

  /// Such as `\u000A`, or `\U000E0041` for a character that needs more digits.
  static func code(_ value: UInt32) -> String {
    value > 0xFFFF ? String(format: "\\U%08X", value) : String(format: "\\u%04X", value)
  }

  /// The text with each of them as its code.
  static func escaped(_ text: String) -> String {
    text.unicodeScalars.reduce(into: "") { $0 += contains($1) ? code($1.value) : String($1) }
  }
}
