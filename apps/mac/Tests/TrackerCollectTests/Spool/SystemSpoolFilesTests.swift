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
    #expect(try SystemSpoolFiles(folder: bench.spool, asideFolder: bench.aside, userID: geteuid() + 1).list().isEmpty)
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

  @Test func aFilePutAsideIsTheSameInItsNewPlace() throws {
    try bench.write(name, Samples.line("a"))
    let file = try #require(try bench.files.list().first)
    #expect(!file.isAside)
    #expect(try !bench.files.putAside(file, ifSizeIs: file.size - 1))
    #expect(try bench.names() == [name] && bench.asideNames().isEmpty)

    #expect(try bench.files.putAside(file, ifSizeIs: file.size))
    #expect(try bench.names().isEmpty && bench.asideNames() == [name])
    #expect(try !bench.files.putAside(file, ifSizeIs: file.size))
    #expect(try bench.files.list().isEmpty)
    let aside = try #require(try bench.files.listAside().first)
    #expect(aside.isAside && aside.inode == file.inode)
    #expect(try bench.files.read(aside, from: 0, count: 1000) == Samples.line("a"))
    #expect(try bench.files.delete(aside, ifSizeIs: aside.size))
    #expect(try bench.asideNames().isEmpty)
    let permissions = try FileManager.default.attributesOfItem(atPath: bench.aside)[.posixPermissions] as? Int
    #expect(permissions == 0o700)
  }

  @Test func aFilePutAsideReplacesNone() throws {
    try bench.write(name, Samples.line("a"))
    for file in try bench.files.list() { #expect(try bench.files.putAside(file, ifSizeIs: file.size)) }
    try bench.write(name, Samples.line("b"))
    let second = try #require(try bench.files.list().first)
    #expect(throws: POSIXError(.EEXIST)) { try bench.files.putAside(second, ifSizeIs: second.size) }
    #expect(try bench.names() == [name])
    #expect(try Data(contentsOf: URL(filePath: "\(bench.aside)/\(name)")) == Samples.line("a"))
  }

  @Test func aFolderThatIsMissingCannotBeListed() {
    #expect(throws: (any Error).self) {
      try SystemSpoolFiles(folder: bench.spool + ".missing", asideFolder: bench.aside).list()
    }
  }
}
