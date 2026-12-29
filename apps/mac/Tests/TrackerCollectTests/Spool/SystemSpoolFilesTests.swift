import Foundation
import Testing
import TrackerCollect

@Suite struct SystemSpoolFilesTests {
  private let bench: SpoolBench
  private let name = Samples.name()

  init() throws {
    bench = try SpoolBench()
  }

  @Test func aReadGivesTheBytesFromTheOffset() throws {
    try bench.write(name, Data("0123456789".utf8))
    let file = try #require(try bench.files.list().first)
    #expect(file.name.text == name)
    #expect(file.size == 10)
    #expect(try bench.files.read(file, from: 3, count: 4) == Data("3456".utf8))
    #expect(try bench.files.read(file, from: 8, count: 4) == Data("89".utf8))
    #expect(try bench.files.read(file, from: 10, count: 4) == Data())
    #expect(try bench.files.read(file, from: 99, count: 4) == Data())
  }

  @Test func theFilesOfAnotherUserAreNotListed() throws {
    try bench.write(name, Samples.line("a"))
    #expect(try SystemSpoolFiles(folder: bench.spool, userID: geteuid() + 1).list().isEmpty)
    #expect(try bench.files.list().count == 1)
  }

  @Test func aFileThatIsGoneIsNeitherReadNorDeleted() throws {
    try bench.write(name, Samples.line("a"))
    let file = try #require(try bench.files.list().first)
    try FileManager.default.removeItem(atPath: bench.path(name))
    #expect(try bench.files.read(file, from: 0, count: 10) == nil)
    #expect(try !bench.files.delete(file, ifSizeIs: file.size))
  }

  @Test func aFileThatReplacedTheListedOneIsNeitherReadNorDeleted() throws {
    try bench.write(name, Samples.line("a"))
    let file = try #require(try bench.files.list().first)
    try FileManager.default.moveItem(atPath: bench.path(name), toPath: bench.path("kept"))
    try bench.write(name, Samples.line("b"))
    #expect(try bench.files.read(file, from: 0, count: 10) == nil)
    #expect(try !bench.files.delete(file, ifSizeIs: file.size))
    #expect(try bench.names() == ["kept", name])
  }

  @Test func aLinkThatReplacedTheListedFileIsNeitherReadNorDeleted() throws {
    try bench.write(name, Samples.line("a"))
    let file = try #require(try bench.files.list().first)
    try FileManager.default.moveItem(atPath: bench.path(name), toPath: bench.path("kept"))
    try FileManager.default.createSymbolicLink(
      atPath: bench.path(name), withDestinationPath: bench.path("kept"))
    #expect(try bench.files.read(file, from: 0, count: 10) == nil)
    #expect(try !bench.files.delete(file, ifSizeIs: file.size))
    #expect(try bench.names() == ["kept", name])
  }

  @Test func aFileOfAnotherSizeIsNotDeleted() throws {
    try bench.write(name, Samples.line("a"))
    let file = try #require(try bench.files.list().first)
    #expect(try !bench.files.delete(file, ifSizeIs: file.size - 1))
    #expect(try bench.names() == [name])
    #expect(try bench.files.delete(file, ifSizeIs: file.size))
    #expect(try bench.names().isEmpty)
  }

  @Test func aFolderThatIsMissingCannotBeListed() {
    #expect(throws: (any Error).self) { try SystemSpoolFiles(folder: bench.spool + ".missing").list() }
  }
}
