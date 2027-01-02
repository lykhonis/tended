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

  @Test func aNewFolderIsItsOwnAndOnlyAnEmptyOneIsRemoved() throws {
    let root = "\(folder.path)/root"
    let first = try PrivateFile.makeNewFolder(below: root)
    let second = try PrivateFile.makeNewFolder(below: root)
    #expect(first != second)
    #expect(RealPath.isBelow(first, root))
    #expect(try mode("root/\(URL(filePath: first).lastPathComponent)") == 0o700)
    for path in [first, root, second, root, root] { try PrivateFile.removeEmptyFolder(path) }
    #expect(try folder.entries().isEmpty)
  }

  @Test func onlyARealFolderOfThisUserIsAnOwnFolder() throws {
    try folder.write("file", to: "file")
    try FileManager.default.createSymbolicLink(atPath: "\(folder.path)/link", withDestinationPath: folder.path)
    #expect(try PrivateFile.isOwnFolder(folder.path))
    #expect(try !PrivateFile.isOwnFolder("\(folder.path)/missing"))
    for path in ["\(folder.path)/file", "\(folder.path)/link", "/usr"] {
      #expect(throws: POSIXError.self) { try PrivateFile.isOwnFolder(path) }
    }
  }

  @Test func aLinkIsNoFolder() throws {
    try FileManager.default.createSymbolicLink(atPath: "\(folder.path)/link", withDestinationPath: "/usr")
    #expect(throws: POSIXError.self) { try PrivateFile.makeFolder("\(folder.path)/link") }
  }
}
