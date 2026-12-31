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

  @Test func aTabOfAnAppWithoutPagesIsNeverJudgedAsTheProofs() {
    for tab in [TabAnswer.tab(address: "http://allowed.localhost/", title: "a"), .privateWindow] {
      #expect(verdict(title: "a", document: nil, tab: tab) == .other)
    }
  }
}

@Suite struct InventedTabsTests {
  private static let chrome = InventedWindows(folder: "/sample", names: [], form: .oneName, pages: ProofPages.all)

  private static func verdict(_ tab: TabAnswer?, title: String? = nil, document: String? = nil)
    -> InventedWindows.Verdict
  {
    chrome.judge(
      WindowReading(
        app: "com.google.Chrome", appName: nil, webAddressApps: [], declaresWebAddresses: true, manifestParent: nil,
        startAddress: nil, title: title, document: document, documentKind: nil, tab: tab))
  }

  private static func verdict(_ address: String, _ title: String?) -> InventedWindows.Verdict {
    verdict(.tab(address: address, title: title))
  }

  @Test func eachPageWithEachOfItsTitlesOrNoneIsOfTheProof() {
    for page in ProofPages.all {
      for title in page.titles.map(Optional.some) + [nil, ""] { #expect(Self.verdict(page.address, title) == .own) }
    }
  }

  @Test(arguments: [
    "http://other.localhost:47613/start", "http://allowed.localhost:47614/start", "http://allowed.localhost/start",
    "https://allowed.localhost:47613/start", "http://user@allowed.localhost:47613/start",
    "http://allowed.localhost:47613/start#a", "http://allowed.localhost:47613/start?a=b",
    "http://allowed.localhost:47613/untitled", "http://allowed.localhost:47613/other",
    "http://allowed.localhost:47613/", "http://allowed.localhost:47613/start/", " http://allowed.localhost:47613/start",
    "HTTP://allowed.localhost:47613/start", "http://allowed.localhost:47613/start\0", "", "about:blank#a",
    "chrome://settings/", "view-source:", "view-source:https://one.example/",
    "view-source:view-source:http://allowed.localhost:47613/start", "https://one.example/",
  ])
  func anyOtherAddressIsOfAnother(address: String) {
    for title in [nil, "", "Tended proof start", "Sample"] { #expect(Self.verdict(address, title) == .other) }
  }

  @Test(arguments: ["Sample", "Tended proof", "tended proof start", "Tended proof start ", "Tended proof start - A"])
  func aPageWithATitleThatNoPageHasIsOfAnother(title: String) {
    for page in ProofPages.all { #expect(Self.verdict(page.address, title) == .other) }
  }

  @Test func aPageWithTheTitleOfAnotherPageIsMixed() {
    for page in ProofPages.all {
      for title in ProofPages.all.flatMap(\.titles) where !page.titles.contains(title) {
        #expect(Self.verdict(page.address, title) == .mixed)
      }
      #expect(Self.verdict("view-source:\(page.address)", ProofPages.start.titles[0]) == .mixed)
    }
  }

  @Test func thePageWithoutATitleAndASourceTakeAPartOfTheirAddress() {
    let untitled = ProofPages.untitled.address
    let source = "view-source:\(ProofPages.excluded.address)"
    for address in [untitled, source] {
      #expect(Self.verdict(address, address) == .own)
      #expect(Self.verdict(address, String(address.dropFirst(9))) == .own)
      #expect(Self.verdict(address, nil) == .own)
      #expect(Self.verdict(address, address + "a") == .other)
    }
    #expect(Self.verdict(ProofPages.start.address, "allowed.localhost:47613/start") == .other)
  }

  @Test func aPrivateWindowAndATabThatCouldNotBeReadAreKeptUnlessTheyHoldMore() {
    for tab in [TabAnswer.privateWindow, .unreadable(.changed), .unreadable(.noPermission)] {
      #expect(Self.verdict(tab) == .own)
      #expect(Self.verdict(tab, title: "Sample") == .other)
      #expect(Self.verdict(tab, document: "/sample/a.txt") == .other)
    }
  }

  @Test(arguments: ["about:blank", "chrome://newtab/", "chrome://new-tab-page/"])
  func theEmptyPagesOfChromeShowNothing(address: String) {
    #expect(Self.verdict(address, "New Tab") == .nothing)
    #expect(Self.verdict(address, nil) == .nothing)
  }

  @Test func thePageOfAccessibilityModesIsToldFromTheEmptyOnes() {
    #expect(Self.verdict("chrome://accessibility/", nil) == .accessibilityModes)
    #expect(Self.verdict("chrome://accessibility/", "Accessibility Internals") == .accessibilityModes)
  }

  @Test(arguments: 0..<40 as Range<UInt64>)
  func onlyAPageOfTheListWithItsTitleOrAPartOfItsAddressIsKept(seed: UInt64) throws {
    var random = SeededGenerator(seed: seed)
    let addresses = ProofPages.all.flatMap { [$0.address, "view-source:\($0.address)"] }
    let titles = ProofPages.all.flatMap(\.titles) + ["Sample", "localhost", "?", ""]
    for _ in 0..<200 {
      var address = Array(try #require(addresses.randomElement(using: &random)).utf8)
      if Bool.random(using: &random) {
        address[Int.random(in: address.indices, using: &random)] = UInt8.random(in: 33...126, using: &random)
      }
      if Int.random(in: 0..<4, using: &random) == 0 {
        address.insert(UInt8.random(in: 33...126, using: &random), at: Int.random(in: address.indices, using: &random))
      }
      let text = String(decoding: address, as: UTF8.self)
      let part = String(text.dropFirst(Int.random(in: 0..<20, using: &random)))
      let title = try #require((titles + [part]).randomElement(using: &random))
      guard Self.verdict(text, title) == .own else { continue }
      let page = try #require(ProofPages.all.first { text == $0.address || text == "view-source:\($0.address)" })
      let takesAPart = page.titles.isEmpty || text.hasPrefix("view-source:")
      #expect(title.isEmpty || (takesAPart ? text.contains(title) : page.titles.contains(title)))
    }
  }
}
