import Foundation
import Network
import Testing

@testable import TrackerWindowProof

@Suite struct ProofPagesTests {
  @Test func eachTitleIsThatOfTheProofAndWhatMustNotBeStoredIsMarked() {
    #expect(Set(ProofPages.all.map(\.host)) == ["allowed.localhost", "excluded.localhost", "private.localhost"])
    for page in ProofPages.all {
      for title in page.titles { #expect(title.contains("Tended proof")) }
      let isForbidden = page.host != "allowed.localhost"
      for text in page.titles + [page.path] { #expect(text.contains("tended-proof-forbidden") == isForbidden) }
      #expect(page.titles.isEmpty == (page == ProofPages.untitled))
    }
    #expect(Set(ProofPages.all.map(\.address)).count == ProofPages.all.count)
    #expect(ProofPages.untitled.query != nil)
    #expect(ProofPages.changing.titles.count > 1)
  }

  private func answer(_ page: ProofPage) -> PageAnswer {
    PageAnswer(to: "GET \(page.target) HTTP/1.1\r\nHost: \(page.host):47613\r\nConnection: keep-alive\r\n\r\n")
  }

  @Test func eachPageIsServedWithItsTitleAndNoneNamesAManifest() {
    for page in ProofPages.all {
      let answer = answer(page)
      #expect(answer.status == "200 OK")
      #expect(answer.body.contains("<title>") == !page.titles.isEmpty)
      if let title = page.titles.first { #expect(answer.body.contains("<title>\(title)</title>")) }
      #expect(!answer.body.contains("manifest"))
      #expect((answer.delay > .zero) == page.isSlow)
    }
    #expect(ProofPages.all.contains { $0.isSlow && $0.host == "excluded.localhost" })
  }

  @Test func thePageThatKeepsChangingShowsOnlyItsTitles() throws {
    let body = answer(ProofPages.changing).body
    let list = try #require(body.firstMatch(of: /const titles = (\[[^\]]*\]);/)).1
    #expect(try JSONDecoder().decode([String].self, from: Data(list.utf8)) == ProofPages.changing.titles)
    #expect(body.contains("}, 200);"))
  }

  @Test(arguments: [
    "GET /start HTTP/1.1\r\nHost: allowed.localhost\r\n\r\n",
    "GET /start HTTP/1.1\r\nHost: other.localhost:47613\r\n\r\n",
    "GET /other HTTP/1.1\r\nHost: allowed.localhost:47613\r\n\r\n",
    "GET /start?a=b HTTP/1.1\r\nHost: allowed.localhost:47613\r\n\r\n",
    "POST /start HTTP/1.1\r\nHost: allowed.localhost:47613\r\n\r\n", "GET /start HTTP/1.1\r\n\r\n", "\r\n\r\n", "",
  ])
  func anythingElseIsNotFound(head: String) {
    let answer = PageAnswer(to: head)
    #expect(answer.status == "404 Not Found")
    #expect(answer.body.isEmpty)
  }
}

@Suite(.timeLimit(.minutes(1))) struct PageServerTests {
  private func fetch(_ page: ProofPage, port: UInt16) async throws -> String {
    let connection = NWConnection(
      host: "127.0.0.1", port: try #require(NWEndpoint.Port(rawValue: port)), using: .tcp)
    connection.start(queue: .global())
    defer { connection.cancel() }
    let head = "GET \(page.target) HTTP/1.1\r\nHost: \(page.host):47613\r\n\r\n"
    connection.send(content: Data(head.utf8), completion: .idempotent)
    var received = Data()
    while !String(decoding: received, as: UTF8.self).contains("</html>") {
      let part = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, any Error>) in
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, error in
          if let error { continuation.resume(throwing: error) } else { continuation.resume(returning: data ?? Data()) }
        }
      }
      try #require(!part.isEmpty)
      received += part
    }
    return String(decoding: received, as: UTF8.self)
  }

  @Test func aPageIsServedAndAPortInUseIsSaid() async throws {
    let server = PageServer(port: 0)
    guard case .ready(let port) = await server.start() else {
      Issue.record("It did not start")
      return
    }
    #expect(await server.start() == .ready(port: port))
    let answer = try await fetch(ProofPages.start, port: port)
    #expect(answer.hasPrefix("HTTP/1.1 200 OK\r\n"))
    #expect(answer.contains("<title>Tended proof start</title>"))

    #expect(await PageServer(port: port).start() == .failed("Port \(port) is in use"))
    server.stop()
  }
}
