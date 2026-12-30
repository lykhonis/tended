/// Pieces of a CSV text by the rules of RFC 4180, with commas between fields and a line feed after each record.
enum CSVText {
  /// The semicolon is no separator here, but LibreOffice also splits at it unless it is in quotes.
  private static let quoted = Set(",;\"\n\r".unicodeScalars)

  static func table(_ rows: [[String]]) -> String {
    rows.map { $0.map(field).joined(separator: ",") + "\n" }.joined()
  }

  /// A name or a title that no spreadsheet takes as a formula: an apostrophe stands before the sign that starts one.
  /// The same after a semicolon, where a spreadsheet of a locale with a decimal comma starts a new field.
  static func text(_ text: String) -> String {
    var guarded = String.UnicodeScalarView()
    var isAtStart = true
    for scalar in PlainText.line(text).unicodeScalars {
      if isAtStart, "=+-@＝＋－＠".unicodeScalars.contains(scalar) { guarded.append("'") }
      guarded.append(scalar)
      isAtStart = scalar == ";" || (isAtStart && (scalar == " " || scalar == "\"" || scalar.properties.isJoinControl))
    }
    return String(guarded)
  }

  private static func field(_ text: String) -> String {
    guard text.unicodeScalars.contains(where: quoted.contains) else { return text }
    var field = "\"".unicodeScalars
    for scalar in text.unicodeScalars {
      if scalar == "\"" { field.append("\"") }
      field.append(scalar)
    }
    field.append("\"")
    return String(field)
  }
}
