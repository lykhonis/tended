import Foundation

struct PageAnswer {
  static let slowness = Duration.seconds(1)

  let status: String
  let body: String
  let delay: Duration

  init(to head: String) {
    let lines = head.components(separatedBy: "\r\n")
    let host = lines.dropFirst().first { $0.lowercased().hasPrefix("host:") }?.dropFirst("host:".count)
      .trimmingCharacters(in: .whitespaces)
    let page = ProofPages.all.first {
      lines[0] == "GET \($0.target) HTTP/1.1" && host == "\($0.host):\(ProofPage.port)"
    }
    status = page == nil ? "404 Not Found" : "200 OK"
    body = page.map(Self.document) ?? ""
    delay = page?.isSlow == true ? Self.slowness : .zero
  }

  var data: Data {
    let head = [
      "HTTP/1.1 \(status)", "Content-Type: text/html; charset=utf-8", "Content-Length: \(body.utf8.count)",
      "Cache-Control: no-store", "Connection: close",
    ]
    return Data("\(head.joined(separator: "\r\n"))\r\n\r\n\(body)".utf8)
  }

  private static func document(of page: ProofPage) -> String {
    let title = page.titles.first.map { "<title>\($0)</title>" } ?? ""
    return """
      <!doctype html>
      <html lang="en">
      <head><meta charset="utf-8">\(title)<link rel="icon" href="data:,"></head>
      <body><p>An invented page of a test</p>\(script(of: page))</body>
      </html>
      """
  }

  private static func script(of page: ProofPage) -> String {
    switch page.behaviour {
    case .plain, .slow: return ""
    case .changesAddress(let path):
      return "<script>setTimeout(() => history.pushState(null, \"\", \"\(path)\"), 3000);</script>"
    case .changesTitle:
      let titles = page.titles.map { "\"\($0)\"" }.joined(separator: ", ")
      return """
        <script>
        const titles = [\(titles)];
        let turn = 0;
        setInterval(() => { turn = (turn + 1) % titles.length; document.title = titles[turn]; }, 200);
        </script>
        """
    }
  }
}
