import Foundation
import Testing
import TrackerCore
import TrackerSetup

@testable import TrackerApp

@Suite struct SupportFolderTests {
  @Test func theFoldersAreForTheOwnerOnlyAndASecondCopyIsRefused() throws {
    let home = FileManager.default.temporaryDirectory.appending(path: "tracker-app-\(UUID().uuidString)")
    try FileManager.default.createDirectory(
      at: home.appending(path: "Library/Application Support"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    let paths = AppPaths(
      bundleName: "Tended Dev", homeDirectory: home.path(percentEncoded: false))

    let first = try #require(try SupportFolder.claim(paths, files: SystemSetupFiles()))
    for folder in [paths.applicationSupport, paths.spool] {
      let permissions = try FileManager.default.attributesOfItem(atPath: folder)[.posixPermissions] as? Int
      #expect(permissions == 0o700, "\(folder)")
    }
    #expect(try SupportFolder.claim(paths, files: SystemSetupFiles()) == nil)

    first.release()
    #expect(try SupportFolder.claim(paths, files: SystemSetupFiles()) != nil)
  }

  @Test func aCopyWithFoldersOfItsOwnIsNoSecondCopy() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "tracker-app-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    for name in ["one", "two"] {
      let sandbox = root.appending(path: name).path(percentEncoded: false)
      let paths = try AppPaths(
        bundleName: "Tended Dev", homeDirectory: "/Users/sample", environment: ["TRACKER_SANDBOX": sandbox])
      #expect(try SupportFolder.claim(paths, files: SystemSetupFiles()) != nil)
    }
  }
}
