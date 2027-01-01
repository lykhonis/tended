import Foundation

extension ConfigType {
  /// The form of the characters of a value, as a regular expression that Foundation and JSON Schema read alike.
  var pattern: String? {
    switch self {
    case .text(_, let pattern): pattern
    case .amount(let decimals): "^[0-9]{1,\(Self.exactDigits - decimals)}(\\.[0-9]{1,\(decimals)})?$"
    case .currency: "^[A-Z]{3}$"
    case .line: "^[^\(RefusedCharacters.pattern)]*$"
    case .path: "^(?:/(?!\\.\\.?(?![^/]))[^/\(RefusedCharacters.pattern)]+)+$"
    case .host: "^[a-z0-9-]+(\\.[a-z0-9-]+)*$"
    case .sitePath: "^/[^?#\(RefusedCharacters.pattern)]*[^/?#\(RefusedCharacters.pattern)]$"
    case .bundle: "^[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)*$"
    case .integer, .boolean, .choice, .list, .map: nil
    }
  }

  /// What is allowed, to follow "must be".
  var allowed: String {
    switch self {
    case .integer(let range) where range.count == 1: "\(range.lowerBound), without quotes"
    case .integer(let range): "a whole number from \(range.lowerBound) to \(range.upperBound), without quotes"
    case .boolean: "`true` or `false`, without quotes"
    case .choice(let choices): Self.alternatives(choices.map { "`\($0)`" })
    case .amount(let decimals): "digits with up to \(decimals) decimals after a point"
    case .currency: "a known ISO 4217 code of 3 capital letters"
    case .text(let length, let pattern):
      "text of \(length.lowerBound) to \(length.upperBound) characters that matches `\(pattern)`"
    case .line(let length):
      "text of \(length.lowerBound) to \(length.upperBound) characters, with no \(RefusedCharacters.description)"
    case .path(let maximumLength):
      "an absolute path of at most \(maximumLength) characters, with no empty, `.` or `..` part, no slash at its end, "
        + "and no \(RefusedCharacters.description)"
    case .host(let maximumLength):
      "a host of at most \(maximumLength) lower-case letters, digits and hyphens, with single dots between its names, "
        + "no scheme and no port"
    case .sitePath(let maximumLength):
      "a path of at most \(maximumLength) characters that begins with `/`, with no slash at its end, no `?`, no `#`, "
        + "and no \(RefusedCharacters.description)"
    case .bundle(let maximumLength):
      "a bundle identifier of at most \(maximumLength) letters, digits and hyphens, with single dots between its parts"
    case .list: "a list"
    case .map: "a map"
    }
  }

  private static func alternatives(_ choices: [String]) -> String {
    [choices.dropLast().joined(separator: ", "), choices.last ?? ""].filter { !$0.isEmpty }.joined(separator: " or ")
  }

  /// Why a value cannot be taken as this type; nil when it can. Nothing is converted to make it fit.
  func problem(with value: ConfigTree) -> ConfigIssueCode? {
    switch (self, value) {
    case (.list, .list), (.map, .map): nil
    case (_, .scalar(let text, let quoted, _)): problem(with: text, quoted: quoted)
    default: .wrongType
    }
  }

  private func problem(with text: String, quoted: Bool) -> ConfigIssueCode? {
    guard !text.isLonger(than: longest), isAllowed(text, quoted: quoted) else { return refusal }
    if case .integer(let range) = self { return Int(text).map(range.contains) == true ? nil : .outOfRange }
    return nil
  }

  private func isAllowed(_ text: String, quoted: Bool) -> Bool {
    switch self {
    case .integer: !quoted && matches(text, "^[0-9]+$")
    case .boolean: !quoted && Self.booleans.contains(text)
    case .choice(let choices): choices.contains(text)
    case .amount, .path, .host, .sitePath, .bundle: matches(text, pattern)
    case .currency: matches(text, pattern) && Money.fractionDigits(currency: text) != nil
    case .text(let length, _), .line(let length):
      length.contains(text.unicodeScalars.count) && matches(text, pattern)
    case .list, .map: false
    }
  }

  /// The most Unicode scalars that an allowed text can have. An integer has no limit: its digits are only matched.
  private var longest: Int {
    switch self {
    case .integer: .max
    case .boolean: Self.longest(of: Self.booleans)
    case .choice(let choices): Self.longest(of: choices)
    case .amount: Self.exactDigits + 1
    case .currency: 3
    case .text(let length, _), .line(let length): length.upperBound
    case .path(let maximumLength), .host(let maximumLength), .sitePath(let maximumLength), .bundle(let maximumLength):
      maximumLength
    case .list, .map: 0
    }
  }

  private var refusal: ConfigIssueCode {
    switch self {
    case .integer, .boolean, .list, .map: .wrongType
    case .choice, .line: .outOfRange
    case .amount: .invalidAmount
    case .currency: .invalidCurrency
    case .text: .invalidID
    case .path: .invalidPath
    case .host: .invalidHost
    case .sitePath: .invalidSitePath
    case .bundle: .invalidBundle
    }
  }

  private static let booleans = ["true", "false"]

  private static func longest(of texts: [String]) -> Int {
    texts.map(\.unicodeScalars.count).max() ?? 0
  }

  /// A `Decimal` holds this many digits whatever they are; with more it could round.
  private static let exactDigits = 38

  /// The whole text has to match. `$` alone would let a line break at the end through, and `NSString` drops a byte order
  /// mark at the beginning, so the length is that of the text itself.
  private func matches(_ text: String, _ pattern: String?) -> Bool {
    guard let pattern else { return true }
    let found = NSString(string: text).range(of: pattern, options: .regularExpression)
    return found == NSRange(location: 0, length: text.utf16.count)
  }
}
