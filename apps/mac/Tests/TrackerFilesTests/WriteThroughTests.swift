import Foundation
import System
import Testing
import TrackerFiles

@Suite struct WriteThroughTests {
  private let folder = FileManager.default.temporaryDirectory.appending(path: "tracker-files-\(UUID().uuidString)")

  @Test func aFileAndItsFolderAreWrittenThroughAndALinkIsAnError() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let (file, link) = (folder.appending(path: "file"), folder.appending(path: "link"))
    try Data("a".utf8).write(to: file)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    try FilePath(file.path).writeThrough()
    try FilePath(folder.path).writeThrough()
    #expect(throws: Errno.tooManySymbolicLinkLevels) { try FilePath(link.path).writeThrough() }
  }

  @Test func aFailureOfBothCallsIsThrown() {
    #expect(throws: Errno.badFileDescriptor) { try FileDescriptor(rawValue: -1).writeThrough() }
  }
}
