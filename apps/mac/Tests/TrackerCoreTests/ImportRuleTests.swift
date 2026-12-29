import Foundation
import Testing

@Suite struct ImportRuleTests {
  @Test func trackerCoreImportsOnlyFoundation() throws {
    let files = try swiftFiles(under: sources)
    try #require(!files.isEmpty, "no source file under \(sources.path)")
    for file in files {
      for module in try importedModules(in: String(contentsOf: file, encoding: .utf8)) where module != "Foundation" {
        Issue.record("\(file.lastPathComponent) imports \(module); TrackerCore may import only Foundation")
      }
    }
  }

  @Test(arguments: [
    ("import AppKit", ["AppKit"]),
    ("  import AppKit", ["AppKit"]),
    ("import Foundation\nimport GRDB\n", ["Foundation", "GRDB"]),
    ("import AppKit\nimport Foundation\n", ["AppKit", "Foundation"]),
    ("import Foundation; import AppKit", ["Foundation", "AppKit"]),
    ("@testable import TrackerStore", ["TrackerStore"]),
    ("@_exported import AppKit", ["AppKit"]),
    ("@_spi(Internals) @preconcurrency import AppKit", ["AppKit"]),
    ("@preconcurrency\nimport AppKit", ["AppKit"]),
    ("public import AppKit", ["AppKit"]),
    ("import struct Foundation.URL", ["Foundation"]),
    ("import class AppKit.NSWorkspace", ["AppKit"]),
    ("import FoundationNetworking", ["FoundationNetworking"]),
    ("// import AppKit", []),
    ("let important = 1", []),
  ])
  func recognisesImports(source: String, modules: [String]) {
    #expect(importedModules(in: source) == modules)
  }

  private var sources: URL {
    (0..<3).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
      .appending(path: "Sources/TrackerCore")
  }

  private func swiftFiles(under folder: URL) throws -> [URL] {
    try FileManager.default.subpathsOfDirectory(atPath: folder.path)
      .filter { $0.hasSuffix(".swift") }
      .map { folder.appending(path: $0) }
  }

  private func importedModules(in source: String) -> [String] {
    let statement =
      #/
      (?:^|;)\s*
      (?:(?:@\w+(?:\([^)]*\))?|public|package|internal|fileprivate|private)\s+)*
      import\s+
      (?:(?:struct|class|enum|protocol|typealias|func|let|var)\s+)?
      `?(\w+)
      /#.anchorsMatchLineEndings()
    return source.matches(of: statement).map { String($0.output.1) }
  }
}
