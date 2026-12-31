import Foundation
import Testing
import TrackerTestSupport

@testable import TrackerCollect

@Suite struct AppManifestTests {
  private let folder: TemporaryFolder

  init() throws {
    folder = try TemporaryFolder(prefix: "app-manifest")
  }

  private func manifest(_ values: [String: Any]) throws -> AppManifest {
    let contents = URL(filePath: folder.path).appending(path: "Sample.app/Contents")
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
      .write(to: contents.appending(path: "Info.plist"))
    return AppManifest.read(from: URL(filePath: folder.path).appending(path: "Sample.app"))
  }

  private static func addressTypes(_ schemes: [[String]]) -> [String: Any] {
    ["CFBundleURLTypes": schemes.map { ["CFBundleURLName": "Sample", "CFBundleURLSchemes": $0] }]
  }

  @Test func anAppWithoutTheKeysDeclaresNothing() throws {
    let expected = AppManifest(declaresWebAddresses: false, parent: nil, startAddress: nil)
    #expect(try manifest(["CFBundleIdentifier": "dev.example.sample"]) == expected)
  }

  @Test(arguments: [
    ([["sample"]], false), ([["sample"], ["https"]], true), ([["sample", "HTTP"]], true), ([], false), ([[]], false),
    ([["httpx"]], false),
  ])
  func onlyTheSchemesOfTheWebCount(schemes: [[String]], declares: Bool) throws {
    #expect(try manifest(Self.addressTypes(schemes)).declaresWebAddresses == declares)
  }

  @Test func anAddressTypeWithoutSchemesDeclaresNothing() throws {
    #expect(try !manifest(["CFBundleURLTypes": [["CFBundleURLName": "Sample"]]]).declaresWebAddresses)
  }

  @Test func aWebAppNamesItsParentAndItsStartAddress() throws {
    let read = try manifest([
      "CrBundleIdentifier": "dev.example.browser", "CrAppModeShortcutURL": "https://allowed.example/start",
    ])
    #expect(
      read
        == AppManifest(
          declaresWebAddresses: false, parent: "dev.example.browser", startAddress: "https://allowed.example/start"))
  }

  @Test func anAppWhoseManifestCannotBeReadCountsAsOneForWebAddresses() throws {
    let unreadable = AppManifest(declaresWebAddresses: true, parent: nil, startAddress: nil)
    #expect(AppManifest.read(from: URL(filePath: folder.path).appending(path: "Missing.app")) == unreadable)
    #expect(try manifest(["CFBundleURLTypes": "https"]) == unreadable)
  }
}
