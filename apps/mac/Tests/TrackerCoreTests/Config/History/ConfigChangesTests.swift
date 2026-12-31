import Foundation
import Testing
import TrackerTestSupport

@testable import TrackerCore

@Suite struct ConfigChangesTests {
  @Test func aRateIsShownAtItsValue() {
    let changes = Config.changes(
      from: document([client("client-a", terms(amount(Decimal(string: "100.00") ?? 0)))]),
      to: document([client("client-a", terms(amount(Decimal(string: "110.2500") ?? 0)))]))
    #expect(changes == [ConfigChange(path: "/clients/client-a/rate", before: "100", after: "110.25")])
  }

  @Test func eachPartOfThePriceIsAChangeOfItsOwn() {
    let changes = Config.changes(
      from: document([client("client-a")]),
      to: document([client("client-a", terms(amount(100, "USD"), agentRate: amount(50, "USD")))]))
    #expect(
      changes == [
        ConfigChange(path: "/clients/client-a/rate", before: nil, after: "100"),
        ConfigChange(path: "/clients/client-a/currency", before: nil, after: "USD"),
        ConfigChange(path: "/clients/client-a/agentRate", before: nil, after: "50"),
      ])
  }

  @Test func settingsAndTermsAreShownAsTheFileWritesThem() {
    let changes = Config.changes(
      from: document([client("client-a", terms(roundingStepMinutes: 6))]),
      to: document(
        settings: GlobalSettings.defaults.with(idleAfterSeconds: 240, roundingMode: .nearest),
        [client("client-a", name: "Other", archived: true, terms(agentBilled: false, agentGrouping: .merged))]))
    #expect(
      changes == [
        ConfigChange(path: "/settings/idleAfterSeconds", before: "180", after: "240"),
        ConfigChange(path: "/settings/roundingMode", before: "up", after: "nearest"),
        ConfigChange(path: "/clients/client-a/name", before: "Name of client-a", after: "Other"),
        ConfigChange(path: "/clients/client-a/archived", before: "false", after: "true"),
        ConfigChange(path: "/clients/client-a/agentBilled", before: "true", after: "false"),
        ConfigChange(path: "/clients/client-a/agentGrouping", before: "separate", after: "merged"),
        ConfigChange(path: "/clients/client-a/roundingStepMinutes", before: "6", after: nil),
      ])
  }

  @Test func whatIsAddedHasNoValueBeforeAndWhatIsRemovedNoneAfter() {
    let added = document(
      [
        client(
          "client-b", terms(agentBilled: false),
          projects: [ConfigProject(id: "website", name: "Website", archived: false)],
          folders: [ConfigFolder(path: "/work/b", projectID: "website")])
      ], ignoredFolders: ["/play/a~b"])
    let changes = Config.changes(from: Config.empty, to: added)
    #expect(
      changes == [
        ConfigChange(path: "/clients/client-b/name", before: nil, after: "Name of client-b"),
        ConfigChange(path: "/clients/client-b/agentBilled", before: nil, after: "false"),
        ConfigChange(path: "/clients/client-b/projects/website/name", before: nil, after: "Website"),
        ConfigChange(path: "/clients/client-b/folders/~1work~1b/path", before: nil, after: "/work/b"),
        ConfigChange(path: "/clients/client-b/folders/~1work~1b/project", before: nil, after: "website"),
        ConfigChange(path: "/ignoredFolders/~1play~1a~0b", before: nil, after: "/play/a~b"),
      ])
    #expect(
      Config.changes(from: added, to: Config.empty)
        == changes.map { ConfigChange(path: $0.path, before: $0.after, after: $0.before) })
  }

  @Test func aSharedFolderAddedOrRemovedIsOneChange() {
    let one = document(sharedFolders: ["/work/shared"])
    let two = document(sharedFolders: ["/work/library", "/work/shared"])
    #expect(
      Config.changes(from: one, to: two) == [
        ConfigChange(path: "/sharedFolders/~1work~1library/path", before: nil, after: "/work/library")
      ])
    #expect(
      Config.changes(from: two, to: one) == [
        ConfigChange(path: "/sharedFolders/~1work~1library/path", before: "/work/library", after: nil)
      ])
  }

  @Test func aFolderOfAClientThatBecomesSharedIsTwoChanges() {
    let own = document([client("client-a", folders: [ConfigFolder(path: "/work", projectID: nil)])])
    #expect(
      Config.changes(from: own, to: document([client("client-a")], sharedFolders: ["/work"])) == [
        ConfigChange(path: "/clients/client-a/folders/~1work/path", before: "/work", after: nil),
        ConfigChange(path: "/sharedFolders/~1work/path", before: nil, after: "/work"),
      ])
  }

  @Test func everySlashOfAPathIsEscaped() {
    let changes = Config.changes(from: Config.empty, to: document(ignoredFolders: ["/play/\u{301}x"]))
    #expect(changes.map(\.path) == ["/ignoredFolders/~1play~1\u{301}x"])
  }

  @Test func anotherOrderIsNoChange() {
    let one = document([client("client-a"), client("client-b")], ignoredFolders: ["/x", "/y"])
    let other = document([client("client-b"), client("client-a")], ignoredFolders: ["/y", "/x"])
    #expect(Config.changes(from: one, to: other).isEmpty)
  }

  /// Documents next to each other differ in a few values only, so one that is left out cannot hide among others.
  @Test(arguments: 0..<300 as Range<UInt64>)
  func everyDifferenceIsShownOnce(seed: UInt64) {
    var random = RandomConfigs(generator: SeededGenerator(seed: seed))
    let documents = [Config.empty] + random.versions().map(\.document)
    for (from, to) in zip(documents, documents.dropFirst()) {
      #expect(Config.changes(from: to, to: to).isEmpty)
      let changes = Config.changes(from: from, to: to)
      #expect(changes.isEmpty == (from == to))
      #expect(Set(changes.map(\.path)).count == changes.count)
      #expect(changes.allSatisfy { $0.before != $0.after })
      #expect(Set(Config.changes(from: to, to: from).map(\.path)) == Set(changes.map(\.path)))
    }
  }

  @Test func aPathIsSplitAndItsPartsAreReadBack() {
    #expect(
      Config.pathParts("/clients/client-b/folders/~1work~1b/path") == [
        "clients", "client-b", "folders", "/work/b", "path",
      ])
    #expect(Config.pathParts("/a/~01") == ["a", "~1"])
    #expect(Config.pathParts("/~0~1") == ["~/"])
  }

  @Test(arguments: 0..<300 as Range<UInt64>)
  func thePartsOfAMadePathAreGivenBack(seed: UInt64) {
    var generator = SeededGenerator(seed: seed)
    let scalars = Array("ab/~01 ü\u{301}".unicodeScalars)
    let parts = (0..<Int.random(in: 0...5, using: &generator)).map { _ in
      var part = String.UnicodeScalarView()
      for _ in 0..<Int.random(in: 0...6, using: &generator) {
        part.append(scalars.randomElement(using: &generator) ?? "a")
      }
      return String(part)
    }
    #expect(Config.pathParts(Config.path(parts)) == parts)
  }
}
