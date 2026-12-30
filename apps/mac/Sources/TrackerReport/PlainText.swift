/// A name or a title as one line of text without anything invisible. It works on scalars, because a mark after a
/// character makes both one `Character` that no longer equals the first.
enum PlainText {
  /// Every stretch of white space and control characters is one space. Characters that only direct or hide text are
  /// left out, but for the joiners that emoji and some scripts need.
  static func line(_ text: String) -> String {
    var line = String.UnicodeScalarView()
    var isAfterSpace = false
    for scalar in text.unicodeScalars where !isHidden(scalar) {
      if scalar.properties.isWhitespace || scalar.properties.generalCategory == .control {
        isAfterSpace = true
        continue
      }
      if isAfterSpace, !line.isEmpty { line.append(" ") }
      isAfterSpace = false
      line.append(scalar)
    }
    return String(line)
  }

  private static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
    let properties = scalar.properties
    return properties.generalCategory == .format && properties.isDefaultIgnorableCodePoint && !properties.isJoinControl
  }
}
