import Foundation

public struct WebAddress: Sendable, Equatable, Codable {
  public static let hostLimit = 253
  public static let schemeLimit = 64
  static let portRange = 1...65_535

  private enum CodingKeys: String, CodingKey {
    case scheme, host, port, path
  }

  public let scheme: String
  public let host: String?
  public let port: Int?
  public let path: String?

  public init(scheme: String, host: String?, port: Int?, path: String?) {
    self.scheme = scheme
    self.host = host
    self.port = port
    self.path = path
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    scheme = try container.decode(String.self, forKey: .scheme)
    host = try container.decodeWhenPresent(String.self, forKey: .host)
    port = try container.decodeWhenPresent(Int.self, forKey: .port)
    path = try container.decodeWhenPresent(String.self, forKey: .path)
  }

  public var effectivePort: Int? {
    if let port { return port }
    return WebAddress.defaultPorts[scheme]
  }

  public static func stored(from text: String) -> WebAddress? {
    guard let components = URLComponents(string: text), let rawScheme = components.scheme else { return nil }
    let scheme = rawScheme.lowercased()
    guard !scheme.isEmpty, scheme.count <= schemeLimit else { return nil }
    guard let defaultPort = defaultPorts[scheme] else {
      return WebAddress(scheme: scheme, host: nil, port: nil, path: nil)
    }
    guard let host = components.encodedHost?.lowercased(), !host.isEmpty, host.count <= hostLimit,
      isPlainHost(host), writtenHostMatches(text, host: host), !hasBackslashBeforeQuery(text)
    else { return nil }
    if let port = components.port, !portRange.contains(port) { return nil }
    let path = cutPath(components.percentEncodedPath)
    return WebAddress(
      scheme: scheme, host: host, port: components.port == defaultPort ? nil : components.port,
      path: path.isEmpty ? nil : path)
  }

  private static func cutPath(_ path: String) -> String {
    let bytes = Array(path.utf8)
    var schemeStart: Int?
    let decoded = PercentDecoding.decode(bytes)
    let residual = PercentDecoding.firstResidualEscape(in: decoded)
    for (index, item) in decoded.enumerated().prefix(residual ?? decoded.count) {
      switch item.value {
      case UInt8(ascii: ";"), UInt8(ascii: "?"), UInt8(ascii: "#"):
        return prefix(bytes, to: item.start)
      case UInt8(ascii: ":")
      where index + 1 < decoded.count && [UInt8(ascii: "/"), UInt8(ascii: "\\")].contains(decoded[index + 1].value):
        return prefix(bytes, to: schemeStart ?? item.start)
      case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"):
        schemeStart = schemeStart ?? item.start
      case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "+"), UInt8(ascii: "-"), UInt8(ascii: "."):
        continue
      default:
        schemeStart = nil
      }
    }
    return residual.map { prefix(bytes, to: decoded[$0].start) } ?? path
  }

  private static func prefix(_ bytes: [UInt8], to end: Int) -> String {
    String(decoding: bytes[..<end], as: UTF8.self)
  }

  private static func isPlainHost(_ host: String) -> Bool {
    if host.hasPrefix("[") && host.hasSuffix("]") {
      return host.dropFirst().dropLast().unicodeScalars.allSatisfy {
        $0.isASCII && ($0.properties.isASCIIHexDigit || ":.".unicodeScalars.contains($0))
      }
    }
    return host.unicodeScalars.allSatisfy {
      $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || "-._".unicodeScalars.contains($0))
    }
  }

  private static func writtenHostMatches(_ text: String, host: String) -> Bool {
    let bytes = Array(text.utf8)
    let marker = Array("://".utf8)
    guard let start = (0..<max(bytes.count - 2, 0)).first(where: { bytes[$0...].starts(with: marker) }) else {
      return false
    }
    let stops = Set("/?#\\".utf8)
    let authority = bytes[(start + marker.count)...].prefix { !stops.contains($0) }
    let hostStart =
      authority.lastIndex(of: UInt8(ascii: "@")).map { authority.index(after: $0) } ?? authority.startIndex
    let afterUserInfo = authority[hostStart...]
    let written: ArraySlice<UInt8>
    if afterUserInfo.first == UInt8(ascii: "[") {
      written = afterUserInfo.prefix { $0 != UInt8(ascii: "]") } + [UInt8(ascii: "]")]
    } else {
      written = afterUserInfo.prefix { $0 != UInt8(ascii: ":") }
    }
    return !written.contains(PercentDecoding.percent)
      && comparableHost(String(decoding: written, as: UTF8.self)) == comparableHost(host)
  }

  private static func hasBackslashBeforeQuery(_ text: String) -> Bool {
    text.utf8.prefix { $0 != UInt8(ascii: "?") && $0 != UInt8(ascii: "#") }.contains(UInt8(ascii: "\\"))
  }

  static func isSameOrBelow(host: String, site: String) -> Bool {
    let candidate = Array(host.utf8)
    let parent = Array(site.utf8)
    guard !parent.isEmpty else { return false }
    return candidate == parent
      || (candidate.count > parent.count && candidate.suffix(parent.count) == parent[...]
        && candidate[candidate.count - parent.count - 1] == UInt8(ascii: "."))
  }

  static func comparableHost(_ text: String) -> String {
    var scalars = Array(text.lowercased().unicodeScalars)
    while scalars.last == "." { scalars.removeLast() }
    let host = String(String.UnicodeScalarView(scalars))
    if scalars.contains(where: { "/?#@:[]".unicodeScalars.contains($0) }) { return host }
    return URLComponents(string: "https://" + host)?.encodedHost?.lowercased() ?? host
  }

  private static let defaultPorts: [String: Int] = ["http": 80, "https": 443]
}
