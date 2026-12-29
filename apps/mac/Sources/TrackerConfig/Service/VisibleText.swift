import TrackerCore

/// Text of the owner's file for a reader who must not miss anything in it: an agent reads characters that nobody sees.
/// So these are more than the characters that a name may not hold, and include the joiners and selectors inside some
/// emoji.
enum VisibleText {
  static func shown(_ text: String) -> String {
    CharacterCode.shown(text, where: isHidden)
  }

  /// For a text whose backslashes are doubled already.
  static func withCodes(_ text: String) -> String {
    CharacterCode.shown(text, doublingBackslashes: false, where: isHidden)
  }

  /// Every control, direction, invisible and tag character.
  private static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.properties.generalCategory {
    case .control, .format, .lineSeparator, .paragraphSeparator: true
    default: scalar.properties.isDefaultIgnorableCodePoint
    }
  }
}
