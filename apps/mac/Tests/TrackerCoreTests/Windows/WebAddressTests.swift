import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct WebAddressTests {
  struct Case: Sendable, CustomTestStringConvertible {
    let text: String
    let stored: WebAddress?
    var testDescription: String { text }
  }

  static let cases: [Case] = [
    Case(
      text: "https://example.com/a/b?q=1#frag",
      stored: WebAddress(scheme: "https", host: "example.com", port: nil, path: "/a/b")),
    Case(
      text: "https://user:secret@Example.COM/x",
      stored: WebAddress(scheme: "https", host: "example.com", port: nil, path: "/x")),
    Case(
      text: "https://user@example.com/x",
      stored: WebAddress(scheme: "https", host: "example.com", port: nil, path: "/x")),
    Case(text: "HTTPS://example.com", stored: WebAddress(scheme: "https", host: "example.com", port: nil, path: nil)),
    Case(
      text: "https://example.com:443/", stored: WebAddress(scheme: "https", host: "example.com", port: nil, path: "/")),
    Case(
      text: "https://example.com:8443/",
      stored: WebAddress(scheme: "https", host: "example.com", port: 8443, path: "/")),
    Case(text: "http://example.com:80/", stored: WebAddress(scheme: "http", host: "example.com", port: nil, path: "/")),
    Case(
      text: "http://example.com:443/", stored: WebAddress(scheme: "http", host: "example.com", port: 443, path: "/")),
    Case(
      text: "https://example.com:80/", stored: WebAddress(scheme: "https", host: "example.com", port: 80, path: "/")),
    Case(
      text: "https://b\u{FC}cher.example/",
      stored: WebAddress(scheme: "https", host: "xn--bcher-kva.example", port: nil, path: "/")),
    Case(
      text: "https://example.com/@user?x#y",
      stored: WebAddress(scheme: "https", host: "example.com", port: nil, path: "/@user")),
    Case(
      text: "https://[::1]:8080/x", stored: WebAddress(scheme: "https", host: "[::1]", port: 8080, path: "/x")),
    Case(
      text: "view-source:https://secret.example/x?q#f",
      stored: WebAddress(scheme: "view-source", host: nil, port: nil, path: nil)),
    Case(text: "mailto:a@example.com", stored: WebAddress(scheme: "mailto", host: nil, port: nil, path: nil)),
    Case(text: "about:blank", stored: WebAddress(scheme: "about", host: nil, port: nil, path: nil)),
    Case(text: "", stored: nil),
    Case(text: "not an address", stored: nil),
    Case(text: "example.com/path", stored: nil),
    Case(text: "https://", stored: nil),
    Case(text: "https:///path", stored: nil),
    Case(text: "https://example.com:0/", stored: nil),
    Case(text: "https://example.com:99999/", stored: nil),
    Case(text: "https://exa mple.com/", stored: nil),
    Case(text: "https://bank%2Eexample/x", stored: nil),
    Case(text: "https://b%61nk.example/x", stored: nil),
    Case(text: "https://bank.example%2E/x", stored: nil),
    Case(text: "https://bank.example%00/x", stored: nil),
    Case(text: "https://b%C3%BCcher.example/", stored: nil),
    Case(text: "https://bank.example\\@news.example/x", stored: nil),
    Case(text: "https://news.example/a\\b?q=1", stored: nil),
    Case(text: "https://news.example\\a", stored: nil),
    Case(
      text: "https://user@bank.example@news.example/x",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/x")),
    Case(
      text: "https://news.example/s;jsessionid=ABC",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/s")),
    Case(
      text: "https://news.example/s%3Ftoken=abc%23frag",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/s")),
    Case(
      text: "https://news.example/s%3ftoken=abc",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/s")),
    Case(
      text: "https://news.example/a/b%23c",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/a/b")),
    Case(
      text: "https://news.example/https://user:pw@host/x",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/")),
    Case(
      text: "https://news.example/web/https://bank.example/x",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/web/")),
    Case(
      text: "https://news.example/web/https:/bank.example/x",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/web/")),
    Case(
      text: "https://news.example/web/HTTP://bank.example/x",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/web/")),
    Case(
      text: "https://news.example/https%3A%2F%2Fbank.example",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/")),
    Case(
      text: "https://news.example/web/view-source%3a%2fbank.example",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/web/")),
    Case(
      text: "https://news.example/a%2Fb/@me/c:d/12:30",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/a%2Fb/@me/c:d/12:30")),
    Case(text: "https://bank.example\\\u{301}@news.example/x", stored: nil),
    Case(text: "https://news.example/a\\\u{301}b", stored: nil),
    Case(text: "https://bank.example/\\\u{200D}x", stored: nil),
    Case(
      text: "https://news.example/a?\u{301}\\b",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/a")),
    Case(
      text: "https://news.example/s%3Bjsessionid=ABC",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/s")),
    Case(
      text: "https://news.example/s%253Ftoken=abc",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/s")),
    Case(
      text: "https://news.example/s%2523frag",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/s")),
    Case(
      text: "https://news.example/s%25253Bx",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/s")),
    Case(
      text: "https://news.example/https%253A%252F%252Fu%253Apw%2540bank.example",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/")),
    Case(
      text: "https://news.example/https:%5C%5Cbank.example",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/")),
    Case(
      text: "https://news.example/http%73://bank.example",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/")),
    Case(
      text: "https://news.example/://bank.example",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/")),
    Case(
      text: "https://news.example/a/12x.y-z+w:/b",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/a/12")),
    Case(
      text: "https://news.example/a:b/c%3Ad/12:30",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/a:b/c%3Ad/12:30")),
    Case(
      text: "https://news.example/s%25%33%46token",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/s")),
    Case(
      text: "https://news.example/a%25%32%33b",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/a")),
    Case(
      text: "https://news.example/50%25off",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/50%25off")),
    Case(
      text: "https://news.example/100%25/x",
      stored: WebAddress(scheme: "https", host: "news.example", port: nil, path: "/100%25/x")),
    Case(text: "https://ba!nk.example/", stored: nil),
    Case(text: "https://ba nk.example/", stored: nil),
    Case(
      text: "https://bank.example/p?q=a\\b",
      stored: WebAddress(scheme: "https", host: "bank.example", port: nil, path: "/p")),
    Case(
      text: "https://a_b-c.example./", stored: WebAddress(scheme: "https", host: "a_b-c.example.", port: nil, path: "/")
    ),
    Case(
      text: "https://[2001:db8::1]/x", stored: WebAddress(scheme: "https", host: "[2001:db8::1]", port: nil, path: "/x")
    ),
  ]

  @Test(arguments: cases) func storedForm(_ example: Case) {
    #expect(WebAddress.stored(from: example.text) == example.stored)
  }

  private func host(ofLength length: Int) -> String {
    let labels = [63, 63, 63, length - 63 * 3 - 3]
    return labels.map { String(repeating: "a", count: $0) }.joined(separator: ".")
  }

  @Test func aHostOf253CharactersIsKeptAndOneOf254IsNoAddress() {
    let limit = host(ofLength: 253)
    #expect(limit.count == 253)
    #expect(WebAddress.stored(from: "https://\(limit)/")?.host == limit)
    #expect(WebAddress.stored(from: "https://\(host(ofLength: 254))/") == nil)
  }

  @Test func aSchemeOf64CharactersIsKeptAndOneOf65IsNoAddress() {
    let limit = String(repeating: "a", count: 64)
    #expect(WebAddress.stored(from: "\(limit)://x")?.scheme == limit)
    #expect(WebAddress.stored(from: "\(limit)a://x") == nil)
  }

  @Test func effectivePortIsTheStoredPortElseTheSchemes() {
    #expect(WebAddress(scheme: "http", host: "example.com", port: nil, path: nil).effectivePort == 80)
    #expect(WebAddress(scheme: "https", host: "example.com", port: nil, path: nil).effectivePort == 443)
    #expect(WebAddress(scheme: "https", host: "example.com", port: 8443, path: nil).effectivePort == 8443)
    #expect(WebAddress(scheme: "view-source", host: nil, port: nil, path: nil).effectivePort == nil)
  }

  @Test func theFormOfAnAddressWithAPortHasNoDefaultPort() throws {
    let address = try #require(WebAddress.stored(from: "https://example.com:443/x"))
    #expect(address.port == nil)
    #expect(address.effectivePort == 443)
  }

  @Test func randomTextNeverStoresAQueryOrAFragmentOrAnAtSignInTheSchemeOrHost() {
    var generator = SeededGenerator(seed: 7)
    let pieces = [
      "http", "https", "view-source", "://", ":", "/", "?", "#", "@", "%", "[", "]", ".", "-", " ", "example", "com",
      "a", "B", "0", "80", "443", "65536", "\u{FC}", "user", "pw", "=", "&",
    ]
    for _ in 0..<3000 {
      let count = Int.random(in: 0..<14, using: &generator)
      let text = (0..<count).map { _ in pieces.randomElement(using: &generator) ?? "" }.joined()
      guard let address = WebAddress.stored(from: text) else { continue }
      #expect(!address.scheme.contains("@") && !(address.host ?? "").contains("@"), "\(text)")
      #expect(!(address.path ?? "").contains("?") && !(address.path ?? "").contains("#"), "\(text)")
      if let port = address.port { #expect((1...65535).contains(port), "\(text)") }
      if address.scheme != "http" && address.scheme != "https" {
        #expect(address.host == nil && address.port == nil && address.path == nil, "\(text)")
      }
    }
  }

  @Test func aRandomUserNameAndPasswordAreNeverStored() {
    var generator = SeededGenerator(seed: 8)
    let letters = Array("abcdefghijklmnopqrstuvwxyz0123456789")
    func token(_ generator: inout SeededGenerator) -> String {
      "q" + String((0..<10).compactMap { _ in letters.randomElement(using: &generator) })
    }
    for _ in 0..<2000 {
      let user = token(&generator)
      let password = token(&generator)
      let userInfo = Bool.random(using: &generator) ? "\(user):\(password)" : user
      let scheme = ["http", "https", "view-source:https"].randomElement(using: &generator) ?? "https"
      let text = "\(scheme)://\(userInfo)@News.Example:8443/story/@me?x=1#top"
      guard let address = WebAddress.stored(from: text) else { continue }
      let stored = [address.scheme, address.host, address.path].compactMap { $0 }.joined(separator: " ")
      #expect(!stored.contains(user) && !stored.contains(password), "\(text)")
    }
  }

  private func decodedFully(_ text: String) -> String {
    var current = Array(text.utf8)
    for _ in 0..<20 {
      var next: [UInt8] = []
      var index = 0
      while index < current.count {
        let hex = current[index...].dropFirst().prefix(2).compactMap { Character(UnicodeScalar($0)).hexDigitValue }
        if current[index] == 37, hex.count == 2 {
          next.append(UInt8(hex[0] * 16 + hex[1]))
          index += 3
        } else {
          next.append(current[index])
          index += 1
        }
      }
      if next == current { break }
      current = next
    }
    return String(decoding: current, as: UTF8.self)
  }

  @Test func noStoredPathHoldsAMarkOrANestedAddressInAnyDepthOfEncoding() {
    var generator = SeededGenerator(seed: 31)
    let pieces = [
      "/", "/", "a", "web", "https", "http", "HTTP", "view-source", ":", "%3A", "%3a", "%253A", "%2F", "%2f",
      "%252F", "%255C", "%5C", "%3F", "%3f", "%253F", "%23", "%2523", ";", "%3B", "%253B", "@", "%40", "x", "b-c",
      "+", ".", "12", "%25", "%2525", "%73", "%2573", "%33", "%46", "%32",
    ]
    for _ in 0..<4000 {
      let count = Int.random(in: 0..<12, using: &generator)
      let path = (0..<count).map { _ in pieces.randomElement(using: &generator) ?? "" }.joined()
      guard let stored = WebAddress.stored(from: "https://news.example/\(path)")?.path else { continue }
      let decoded = decodedFully(stored)
      #expect(!decoded.contains(";") && !decoded.contains("?") && !decoded.contains("#"), "\(path) stored \(stored)")
      #expect(decoded.firstMatch(of: /:[\/\\]/) == nil, "\(path) stored \(stored)")
    }
  }

  @Test func aPathOf100000LettersIsStoredInWellUnderASecond() {
    let text = "https://news.example/" + String(repeating: "a", count: 100_000)
    let clock = ContinuousClock()
    let elapsed = clock.measure { _ = WebAddress.stored(from: text) }
    #expect(elapsed < .seconds(1), "\(elapsed)")
  }

  @Test func aPathOfEscapesAndColonsIsStoredInWellUnderASecond() {
    let clock = ContinuousClock()
    for part in ["%25", "a:b", "%2525", "a.", "%3A", "x1"] {
      let text = "https://news.example/" + String(repeating: part, count: 30_000)
      let elapsed = clock.measure { _ = WebAddress.stored(from: text) }
      #expect(elapsed < .seconds(1), "\(part) \(elapsed)")
    }
  }
}
