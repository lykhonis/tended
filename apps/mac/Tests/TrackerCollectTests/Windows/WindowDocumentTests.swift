import Testing
import TrackerCore
import TrackerTestSupport

@testable import TrackerCollect

@Suite struct WindowDocumentTests {
  @Test func theKindIsWhatTheFileSystemSays() throws {
    let folder = try TemporaryFolder(prefix: "window-document")
    try folder.write("Invented", to: "notes.txt")
    #expect(WindowDocument.kind(of: "\(folder.path)/notes.txt") == .file)
    #expect(WindowDocument.kind(of: folder.path) == .folder)
    #expect(WindowDocument.kind(of: "\(folder.path)/missing.txt") == nil)
  }

  @Test(arguments: [
    ("file:///sample/notes.txt", "/sample/notes.txt"),
    ("file:///sample/my%20folder/", "/sample/my folder"),
    ("file://localhost/sample", "/sample"),
    ("file:///", "/"),
    ("file://other.example/sample", nil),
    ("https://allowed.example/sample", nil),
    ("/sample/notes.txt", nil),
    ("", nil),
  ])
  func onlyAFileOfThisMacIsADocument(reported: String, path: String?) {
    #expect(WindowDocument.path(from: reported) == path)
  }
}
