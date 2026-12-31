import Foundation

enum TitleComparison {
  static let minimumLength = 4
  static let addressByteLimit = 8_192
  static let valueLimit = 128
  static let titleScalarLimit = 4_000
  static let decodeRounds = 8

  private struct Needle {
    let bytes: [UInt8]
    let folded: Bool
  }

  static func holds(_ title: String, of address: String) -> Bool {
    guard address.utf8.count <= addressByteLimit, title.unicodeScalars.count <= titleScalarLimit,
      let components = URLComponents(string: address), let needles = needles(of: components),
      let text = decodedText(Array(title.utf8), validated: false)
    else { return true }
    let folded = comparable(text, folded: true)
    let cased = comparable(text, folded: false)
    return needles.contains { contains($0.folded ? folded : cased, $0.bytes) }
  }

  private static func needles(of components: URLComponents) -> [Needle]? {
    let query = components.percentEncodedQuery
    let fragment = components.percentEncodedFragment
    let queryValues = values(of: query, separators: ["&"])
    let fragmentIsQuery = fragment?.utf8.contains(UInt8(ascii: "=")) ?? false
    let fragmentValues = fragmentIsQuery ? values(of: fragment, separators: ["&", "?"]) : []
    guard queryValues.count + fragmentValues.count <= valueLimit else { return nil }
    var parts: [(text: String, folded: Bool, minimum: Int)] = []
    for credential in [components.percentEncodedUser, components.percentEncodedPassword] {
      if let credential { parts.append((credential, true, 1)) }
    }
    if let query { parts.append((query, true, minimumLength)) }
    if let fragment { parts.append((fragment, fragmentIsQuery, minimumLength)) }
    for value in queryValues + fragmentValues { parts.append((value, true, minimumLength)) }
    var needles: [Needle] = []
    for part in parts {
      guard let text = decodedText(Array(part.text.utf8), validated: true) else { return nil }
      let bytes = comparable(text, folded: part.folded)
      if bytes.count >= part.minimum {
        needles.append(Needle(bytes: bytes, folded: part.folded))
      }
    }
    return needles
  }

  private static func values(of text: String?, separators: Set<Character>) -> [String] {
    guard let text else { return [] }
    return text.split(whereSeparator: { separators.contains($0) }).map { segment in
      guard let equals = segment.firstIndex(of: "=") else { return String(segment) }
      return String(segment[segment.index(after: equals)...])
    }
  }

  private static func decodedText(_ bytes: [UInt8], validated: Bool) -> String? {
    let decoded = PercentDecoding.decode(bytes)
    guard decoded.allSatisfy({ $0.depth <= decodeRounds }), PercentDecoding.firstResidualEscape(in: decoded) == nil
    else { return nil }
    let plain = decoded.map { $0.value == UInt8(ascii: "+") ? UInt8(ascii: " ") : $0.value }
    return validated ? String(validating: plain, as: UTF8.self) : String(decoding: plain, as: UTF8.self)
  }

  private static func comparable(_ text: String, folded: Bool) -> [UInt8] {
    let base = text.decomposedStringWithCompatibilityMapping
    var kept = String.UnicodeScalarView()
    var pendingSpace = false
    for scalar in (folded ? base.lowercased() : base).unicodeScalars {
      if scalar.properties.isWhitespace {
        pendingSpace = !kept.isEmpty
      } else if !isInvisible(scalar) {
        if pendingSpace { kept.append(" ") }
        pendingSpace = false
        kept.append(scalar)
      }
    }
    return Array(String(kept).utf8)
  }

  private static func isInvisible(_ scalar: Unicode.Scalar) -> Bool {
    let invisible: Set<Unicode.GeneralCategory> = [.nonspacingMark, .enclosingMark, .format, .control]
    return scalar.properties.isDefaultIgnorableCodePoint || invisible.contains(scalar.properties.generalCategory)
  }

  private static func contains(_ haystack: [UInt8], _ needle: [UInt8]) -> Bool {
    guard !needle.isEmpty else { return false }
    var failure = [Int](repeating: 0, count: needle.count)
    var matched = 0
    for index in 1..<needle.count {
      while matched > 0 && needle[index] != needle[matched] { matched = failure[matched - 1] }
      if needle[index] == needle[matched] { matched += 1 }
      failure[index] = matched
    }
    matched = 0
    for byte in haystack {
      while matched > 0 && byte != needle[matched] { matched = failure[matched - 1] }
      if byte == needle[matched] { matched += 1 }
      if matched == needle.count { return true }
    }
    return false
  }
}
