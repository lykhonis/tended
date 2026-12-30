import Foundation
import Testing
import TrackerCore
import TrackerSetup

@testable import TrackerApp

@Suite struct SupportFolderTests {
  @Test func theFoldersAreForTheOwnerOnlyAndASecondCopyIsRefused() async throws {
    try await withTemporaryFolder { home in
      try FileManager.default.createDirectory(
        atPath: "\(home)/Library/Application Support", withIntermediateDirectories: true)
      let paths = AppPaths(bundleName: "Tended Dev", homeDirectory: home)

      let first = try #require(try SupportFolder.claim(paths, files: SystemSetupFiles()))
      for folder in [paths.applicationSupport, paths.spool] {
        let permissions = try FileManager.default.attributesOfItem(atPath: folder)[.posixPermissions] as? Int
        #expect(permissions == 0o700, "\(folder)")
      }
      #expect(try SupportFolder.claim(paths, files: SystemSetupFiles()) == nil)

      first.release()
      #expect(try SupportFolder.claim(paths, files: SystemSetupFiles()) != nil)
    }
  }

  @Test func aCopyWithFoldersOfItsOwnIsNoSecondCopy() async throws {
    try await withTemporaryFolder { root in
      for name in ["one", "two"] {
        let paths = try AppPaths(
          bundleName: "Tended Dev", homeDirectory: "/Users/sample", environment: ["TRACKER_SANDBOX": "\(root)/\(name)"])
        #expect(try SupportFolder.claim(paths, files: SystemSetupFiles()) != nil)
      }
    }
  }
}
