import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@testable import TrackerWindowProof

@Suite struct InventedWindowsTests {
  private let folder: TemporaryFolder
  private let invented: String

  init() throws {
    folder = try TemporaryFolder(prefix: "invented-windows")
    invented = "\(folder.path)/invented"
    for name in ["invented", "invented-other"] {
      try FileManager.default.createDirectory(atPath: "\(folder.path)/\(name)", withIntermediateDirectories: false)
      try folder.write("Sample", to: "\(name)/a.txt")
    }
  }

  private func verdict(
    title: String?, document: String?, tab: TabAnswer? = nil, form: InventedWindows.TitleForm = .oneName
  ) -> InventedWindows.Verdict {
    InventedWindows(folder: invented, names: ["a.txt", "a", "Project"], form: form).judge(
      WindowReading(
        app: "dev.example.editor", appName: nil, webAddressApps: [], declaresWebAddresses: false, manifestParent: nil,
        startAddress: nil, title: title, document: document, documentKind: nil, tab: tab))
  }

  @Test func aDocumentOfTheProofIsItsOwnUnderEachNameOfItsPath() throws {
    try FileManager.default.createSymbolicLink(atPath: "\(folder.path)/way", withDestinationPath: invented)
    for path in ["\(invented)/a.txt", "\(folder.path)/way/a.txt", "\(invented)/../invented/a.txt"] {
      #expect(verdict(title: nil, document: path) == .own)
      #expect(verdict(title: "a.txt", document: path) == .own)
    }
    #expect(verdict(title: "a", document: "\(invented)/moved away.txt") == .own)
  }

  @Test func aDocumentElsewhereIsOfAnother() throws {
    try FileManager.default.createSymbolicLink(
      atPath: "\(invented)/out", withDestinationPath: "\(folder.path)/invented-other")
    try FileManager.default.createSymbolicLink(
      atPath: "\(invented)/lost.txt", withDestinationPath: "\(folder.path)/missing.txt")
    let elsewhere = [
      "\(folder.path)/invented-other/a.txt", "\(invented)-other/a.txt", "\(invented)/../invented-other/a.txt",
      "\(invented)/out/a.txt", "\(invented)/out/missing.txt", "\(invented)/lost.txt",
      "\(invented)/missing/../../invented-other/a.txt", "\(folder.path)/a.txt", "/", "invented/a.txt",
      "\(invented)/a.txt\0/other", invented,
    ]
    for path in elsewhere {
      #expect(verdict(title: "a.txt", document: path) == .other)
      #expect(verdict(title: nil, document: path) == .other)
    }
  }

  @Test(arguments: ["Private diary", "a.txt — Private diary", "a.txt ", "A.TXT", "a.txt — a.txt"])
  func aTitleThatIsNoNameOfTheProofIsOfAnother(title: String) {
    #expect(verdict(title: title, document: nil) == .other)
    #expect(verdict(title: title, document: "\(invented)/a.txt") == .other)
  }

  @Test(
    arguments: [
      ("a.txt — Project", .own), ("Project", .own), ("Project — Private", .other), ("Private — Project", .other),
      ("a.txt - Project", .other), ("a.txt —  — Project", .other),
    ] as [(String, InventedWindows.Verdict)])
  func eachPartOfATitleThatIsJoinedIsJudged(title: String, expected: InventedWindows.Verdict) {
    for document in [nil, "\(invented)/a.txt"] {
      #expect(verdict(title: title, document: document, form: .namesJoined(by: " — ")) == expected)
    }
  }

  @Test func aWindowWithoutATitleAndADocumentShowsNothing() {
    #expect(verdict(title: nil, document: nil) == .nothing)
    #expect(verdict(title: "", document: nil) == .nothing)
  }

  @Test func aTabIsNeverJudgedAsTheProofs() {
    for tab in [TabAnswer.tab(address: "http://allowed.localhost/", title: "a"), .privateWindow] {
      #expect(verdict(title: "a", document: nil, tab: tab) == .other)
    }
  }
}
