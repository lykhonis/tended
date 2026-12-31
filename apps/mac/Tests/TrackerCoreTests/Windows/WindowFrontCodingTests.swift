import Foundation
import Testing
import TrackerCore

@Suite struct WindowFrontCodingTests {
  private let samples: [WindowFront] = [
    .none,
    .withheld,
    shownApp("com.example.editor", name: "Editor"),
    .shown(
      ShownWindow(
        app: "com.example.editor", appName: "Editor", title: "notes.txt", document: "/Users/example/notes.txt",
        documentKind: .file, address: nil, webApp: nil)),
    .shown(
      ShownWindow(
        app: "com.example.browser", appName: "Browser", title: "Story", document: nil, documentKind: nil,
        address: WebAddress(scheme: "https", host: "news.example", port: 8443, path: "/story"), webApp: nil)),
    .shown(
      ShownWindow(
        app: "com.example.browser.app.abc", appName: "News", title: nil, document: nil, documentKind: nil,
        address: nil, webApp: WebAppOrigin(parent: "com.example.browser", host: "news.example"))),
  ]

  private func json(_ front: WindowFront) throws -> [String: Any] {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let object = try JSONSerialization.jsonObject(with: encoder.encode(front))
    return try #require(object as? [String: Any])
  }

  @Test func everySampleEncodesAndDecodesToItself() throws {
    for sample in samples {
      let data = try JSONEncoder().encode(sample)
      #expect(try JSONDecoder().decode(WindowFront.self, from: data) == sample)
    }
  }

  @Test func withheldAndNoneEncodeTheStateAlone() throws {
    #expect(try json(.withheld) as? [String: String] == ["state": "withheld"])
    #expect(try json(.none) as? [String: String] == ["state": "none"])
  }

  @Test func aShownWindowEncodesItsFieldsBesideTheState() throws {
    let object = try json(samples[4])
    #expect(object["state"] as? String == "shown")
    #expect(object["app"] as? String == "com.example.browser")
    #expect(object["appName"] as? String == "Browser")
    #expect(object["title"] as? String == "Story")
    let address = try #require(object["address"] as? [String: Any])
    #expect(address["scheme"] as? String == "https")
    #expect(address["host"] as? String == "news.example")
    #expect(address["port"] as? Int == 8443)
    #expect(address["path"] as? String == "/story")
    #expect(object["document"] == nil && object["webApp"] == nil && object["documentKind"] == nil)
  }

  @Test func aWebAppEncodesItsOrigin() throws {
    let object = try json(samples[5])
    let origin = try #require(object["webApp"] as? [String: String])
    #expect(origin == ["parent": "com.example.browser", "host": "news.example"])
  }

  @Test func aDocumentKindIsItsWord() throws {
    #expect(try json(samples[3])["documentKind"] as? String == "file")
  }

  @Test func theFormOfAnObservationLineDecodes() throws {
    let text = #"{"state":"shown","app":"com.example.editor","title":"t","document":"/a","documentKind":"folder"}"#
    let front = try JSONDecoder().decode(WindowFront.self, from: Data(text.utf8))
    #expect(
      front
        == .shown(
          ShownWindow(
            app: "com.example.editor", appName: nil, title: "t", document: "/a", documentKind: .folder,
            address: nil, webApp: nil)))
  }

  @Test func anUnknownStateDoesNotDecode() {
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(WindowFront.self, from: Data(#"{"state":"hidden"}"#.utf8))
    }
  }

  @Test func aShownStateWithoutAnAppDoesNotDecode() {
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(WindowFront.self, from: Data(#"{"state":"shown"}"#.utf8))
    }
  }
}
