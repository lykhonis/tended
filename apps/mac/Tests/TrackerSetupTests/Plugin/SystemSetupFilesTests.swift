import Foundation
import System
import Testing
import TrackerSetup

@Suite struct SystemSetupFilesTests {
  private let folder: TemporaryFolder
  private let files = SystemSetupFiles()

  init() throws {
    folder = try TemporaryFolder()
  }

  @Test func aMoveReplacesNothingNotEvenAnEmptyFolder() throws {
    let source = "\(folder.path)/source"
    let target = "\(folder.path)/target"
    try files.createFolder(source)
    try files.createFile("\(source)/file", Data("a".utf8))
    try files.createFolder(target)
    let before = try Snapshot(folder.path)
    #expect(throws: Errno.fileExists) { try files.move(source, to: target) }
    #expect(try Snapshot(folder.path) == before)
  }

  @Test func whatExistsIsNotCreatedAgain() throws {
    let path = "\(folder.path)/file"
    try files.createFile(path, Data("a".utf8))
    #expect(throws: Errno.fileExists) { try files.createFile(path, Data("b".utf8)) }
    #expect(throws: Errno.fileExists) { try files.createFolder(path) }
    #expect(try files.read(path) == Data("a".utf8))
  }

  @Test func aFileAndAFolderAreWrittenThroughAndALinkIsNot() throws {
    let file = "\(folder.path)/file"
    let link = "\(folder.path)/link"
    try files.createFile(file, Data("a".utf8))
    try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: file)
    try files.writeThrough(file)
    try files.writeThrough(folder.path)
    #expect(throws: Errno.tooManySymbolicLinkLevels) { try files.writeThrough(link) }
  }

  @Test func aLockIsHeldUntilItIsReleased() throws {
    let file = "\(folder.path)/lock"
    let lock = try #require(try files.lock(file))
    #expect(try files.lock(file) == nil)
    #expect(try files.lock("\(file).other") != nil)
    lock.release()
    #expect(try files.lock(file) != nil)
  }

  @Test func onlyAnEmptyFolderIsRemovedWhenEmpty() throws {
    let path = "\(folder.path)/folder"
    try files.createFolder(path)
    try files.createFile("\(path)/file", Data())
    try files.removeFolderIfEmpty(path)
    #expect(try files.kind(of: path) == .folder)
    try files.remove("\(path)/file")
    try files.removeFolderIfEmpty(path)
    #expect(try files.kind(of: path) == nil)
  }
}
