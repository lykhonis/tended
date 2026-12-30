import Foundation
import Testing

@testable import TrackerSetup

@Suite struct OwnedFilesTests {
  private let folder: TemporaryFolder
  private let content = ["package.json": Data("{}".utf8), "src/index.ts": Data("export default {};\n".utf8)]

  init() throws {
    folder = try TemporaryFolder()
    try FileManager.default.createDirectory(atPath: "\(folder.path)/src", withIntermediateDirectories: false)
    for (name, data) in content { try write(name, data) }
  }

  @Test func theSameContentIsHeldAndAnExtraFileDoesNotCount() throws {
    #expect(holds)
    try write("src/.DS_Store", Data("x".utf8))
    #expect(holds)
  }

  @Test func otherContentIsNotHeld() throws {
    try write("src/index.ts", Data("export default [];\n".utf8))
    #expect(!holds)
  }

  @Test func aMissingFileIsNotHeld() throws {
    try FileManager.default.removeItem(atPath: "\(folder.path)/src/index.ts")
    #expect(!holds)
  }

  private var holds: Bool { SystemSetupFiles().holds(content, in: folder.path) }

  private func write(_ name: String, _ data: Data) throws {
    try data.write(to: URL(filePath: "\(folder.path)/\(name)"))
  }
}
