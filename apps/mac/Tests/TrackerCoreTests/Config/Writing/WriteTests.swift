import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct WriteTests {
  @Test(arguments: 0..<1000 as Range<UInt64>)
  func readingWhatWasWrittenGivesTheSameDocument(seed: UInt64) throws {
    var random = RandomConfigs(generator: SeededGenerator(seed: seed))
    let document = random.document()
    #expect(try readDocument(Config.write(document), current: document) == document)
  }

  @Test func theEmptyConfigurationIsOnlyItsVersion() {
    #expect(Config.write(Config.empty) == .map([entry("version", plain("1"))], nil))
  }

  @Test func onlyWhatDiffersFromADefaultIsWrittenInAFixedOrder() throws {
    let written = document(
      settings: .defaults.with(idleAfterSeconds: 240, roundingMode: RoundingMode.none),
      [
        client(
          "client-a", name: "no", archived: true,
          terms(
            amount(try #require(Decimal(string: "100.50"))), agentRate: amount(50), agentBilled: false,
            attendedWaitLimitSeconds: 600, roundingMode: .up),
          projects: [ConfigProject(id: "website", name: "Website", archived: false)],
          folders: [ConfigFolder(path: "/work", projectID: "website"), ConfigFolder(path: "/a", projectID: nil)]),
        client("client-b", name: "B"),
      ], ignoredFolders: ["/play"], sharedFolders: ["/shared", "/both"])
    #expect(
      Config.write(written)
        == .map(
          [
            entry("version", plain("1")),
            entry(
              "settings", .map([entry("idleAfterSeconds", plain("240")), entry("roundingMode", quoted("none"))], nil)),
            entry(
              "clients",
              .list(
                [
                  .map(
                    [
                      entry("id", quoted("client-a")), entry("name", quoted("no")), entry("archived", plain("true")),
                      entry("rate", quoted("100.5")), entry("currency", quoted("EUR")),
                      entry("agentBilled", plain("false")), entry("agentRate", quoted("50")),
                      entry("attendedWaitLimitSeconds", plain("600")), entry("roundingMode", quoted("up")),
                      entry(
                        "projects",
                        .list([.map([entry("id", quoted("website")), entry("name", quoted("Website"))], nil)], nil)),
                      entry(
                        "folders",
                        .list(
                          [
                            .map([entry("path", quoted("/work")), entry("project", quoted("website"))], nil),
                            .map([entry("path", quoted("/a"))], nil),
                          ], nil)),
                    ], nil),
                  .map([entry("id", quoted("client-b")), entry("name", quoted("B"))], nil),
                ], nil)),
            entry("ignoredFolders", .list([quoted("/play")], nil)),
            entry(
              "sharedFolders",
              .list(
                [.map([entry("path", quoted("/shared"))], nil), .map([entry("path", quoted("/both"))], nil)], nil)),
          ], nil))
  }

  @Test func theRulesAndTheCaptureSettingsAreWrittenInAFixedOrder() {
    let written = document([
      client("client-a", name: "A").replacing(
        sites: [
          ConfigSite(site: SitePattern(host: "code.example", port: 8443, path: "/a"), projectID: "website"),
          ConfigSite(site: SitePattern(host: "a.example", port: nil, path: nil), projectID: nil),
        ], apps: [ConfigApp(bundleID: "com.example.b", projectID: "website")])
    ]).replacing(
      ignoredSites: [SitePattern(host: "video.example", port: nil, path: "/x")], ignoredApps: ["com.example.game"],
      capture: CaptureSettings(
        windows: true, chromeTabs: false, excludedApps: ["com.example.chat"], excludedSites: ["bank.example"]))
    #expect(
      Config.write(written)
        == .map(
          [
            entry("version", plain("1")),
            entry(
              "clients",
              .list(
                [
                  .map(
                    [
                      entry("id", quoted("client-a")), entry("name", quoted("A")),
                      entry(
                        "sites",
                        .list(
                          [
                            .map(
                              [
                                entry("host", quoted("code.example")), entry("port", plain("8443")),
                                entry("path", quoted("/a")), entry("project", quoted("website")),
                              ], nil),
                            .map([entry("host", quoted("a.example"))], nil),
                          ], nil)),
                      entry(
                        "apps",
                        .list(
                          [.map([entry("bundle", quoted("com.example.b")), entry("project", quoted("website"))], nil)],
                          nil)),
                    ], nil)
                ], nil)),
            entry(
              "ignoredSites",
              .list([.map([entry("host", quoted("video.example")), entry("path", quoted("/x"))], nil)], nil)),
            entry("ignoredApps", .list([quoted("com.example.game")], nil)),
            entry(
              "capture",
              .map(
                [
                  entry("windows", plain("true")), entry("excludedApps", .list([quoted("com.example.chat")], nil)),
                  entry("excludedSites", .list([quoted("bank.example")], nil)),
                ], nil)),
          ], nil))
  }

  @Test func aFileWithSharedFoldersIsWrittenBackWithTheSamePaths() throws {
    let tree = try SampleYAML.tree("version: 1\nsharedFolders:\n  - path: /work/shared\n  - path: /work/library")
    let read = try readDocument(tree)
    #expect(read.sharedFolders.map(\.path) == ["/work/shared", "/work/library"])
    #expect(try readDocument(Config.write(read)) == read)
  }

  private func entry(_ key: String, _ value: ConfigTree) -> ConfigTreeEntry {
    ConfigTreeEntry(key: key, keyMark: nil, value: value)
  }

  private func plain(_ text: String) -> ConfigTree { .scalar(text, quoted: false, nil) }
  private func quoted(_ text: String) -> ConfigTree { .scalar(text, quoted: true, nil) }
}
