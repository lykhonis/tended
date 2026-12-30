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
  static let pattern = ranges.map { CharacterCode.code($0.lowerBound) + "-" + CharacterCode.code($0.upperBound) }
    .joined()

  static func contains(_ scalar: Unicode.Scalar) -> Bool {
    ranges.contains { $0.contains(scalar.value) }
  }

  /// The text with each of them as its code.
  static func escaped(_ text: String) -> String {
    CharacterCode.shown(text, doublingBackslashes: false, where: contains)
  }
}

/// The form in which a text shows characters that a reader would miss or misread. Which ones those are is up to each
/// text: a name may hold joiners and tags, which a text for an agent must show.
public enum CharacterCode {
  /// Such as `\u000A`, or `\U000E0041` for a character that needs more digits.
  static func code(_ value: UInt32) -> String {
    value > 0xFFFF ? String(format: "\\U%08X", value) : String(format: "\\u%04X", value)
  }

  /// The text with a code for each character that `isCoded` names. A backslash is doubled, so that a code that somebody
  /// typed is not taken for the character; not so in a text where that has been done, or where it does not matter.
  public static func shown(
    _ text: String, doublingBackslashes: Bool = true, where isCoded: (Unicode.Scalar) -> Bool
  ) -> String {
    // By Unicode scalar, because a backslash and a joiner after it are one `Character`.
    text.unicodeScalars.reduce(into: "") { shown, scalar in
      if isCoded(scalar) {
        shown += code(scalar.value)
      } else {
        shown += doublingBackslashes && scalar == "\\" ? "\\\\" : String(scalar)
      }
    }
  }
}
