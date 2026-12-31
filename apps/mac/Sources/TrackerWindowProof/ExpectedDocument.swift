import TrackerCore

struct ExpectedDocument {
  let path: String

  func isNamed(by window: ShownWindow) -> Bool {
    guard let document = window.document.flatMap(RealPath.of) else { return false }
    return document == RealPath.of(path)
  }

  func problem(in window: ShownWindow?) -> String? {
    guard let window else { return "its window was not seen" }
    guard window.document != nil else { return "it reported no document" }
    guard isNamed(by: window) else { return "it reported another document of the proof" }
    return window.documentKind == .file ? nil : "it reported its document with the wrong kind or none"
  }
}
