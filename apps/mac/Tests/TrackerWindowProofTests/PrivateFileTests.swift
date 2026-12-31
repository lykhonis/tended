import Foundation
import Testing
import TrackerTestSupport

@testable import TrackerWindowProof

@Suite struct PrivateFileTests {
  private let folder: TemporaryFolder

  init() throws {
    folder = try TemporaryFolder(prefix: "private-file")
  }

  private func mode(_ name: String) throws -> Int? {
    try FileManager.default.attributesOfItem(atPath: "\(folder.path)/\(name)")[.posixPermissions] as? Int
  }

  @Test func onlyTheOwnerReadsWhatIsWrittenAndTheFoldersMadeForIt() throws {
    try PrivateFile.write(Data("one".utf8), to: "\(folder.path)/a/b/file")
    #expect(try [mode("a"), mode("a/b"), mode("a/b/file")] == [0o700, 0o700, 0o600])
    try PrivateFile.write(Data("two".utf8), to: "\(folder.path)/a/b/file")
    #expect(try folder.text("a/b/file") == "two")
    #expect(try folder.entries() == ["a", "a/b", "a/b/file"])
  }

  @Test func aFolderAndAFileFromBeforeAreClosed() throws {
    try FileManager.default.createDirectory(
      atPath: "\(folder.path)/old", withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
    try folder.write("old", to: "old/file")
    try PrivateFile.write(Data("new".utf8), to: "\(folder.path)/old/file")
    #expect(try [mode("old"), mode("old/file")] == [0o700, 0o600])
  }

  @Test func aLinkIsNoFolder() throws {
    try FileManager.default.createSymbolicLink(atPath: "\(folder.path)/link", withDestinationPath: "/usr")
    #expect(throws: POSIXError.self) { try PrivateFile.makeFolder("\(folder.path)/link") }
  }
}
