import Foundation
import Testing
import TrackerCore

@Suite struct ReadDocumentTests {
  @Test func aWholeFileIsRead() throws {
    let tree = try SampleYAML.tree(
      """
      # yaml-language-server: $schema=./config.schema.json
      version: 1

      settings:
        idleAfterSeconds: 240
        attendedWaitLimitSeconds: 0
        readingSecondsPer1000Tokens: 100
        readingLimitSeconds: 3600
        agentRunLimitSeconds: 60
        roundingStepMinutes: 6
        roundingMode: none

      clients:
        - id: client-a
          name: "Client A"
          rate: "100.00"
          currency: EUR
          agentBilled: false
          agentRate: 50.5
          agentGrouping: merged
          attendedWaitBilled: false
          attendedWaitLimitSeconds: 300
          roundingStepMinutes: 1
          roundingMode: "none"
          projects:
            - id: website
              name: "Website"
            - id: app
              name: App
              archived: true
          folders:
            - path: /Users/example/work/client-a
            - path: /Users/example/work/client-a/site
              project: website
        - id: client-b
          name: "Client B"
          archived: true

      ignoredFolders:
        - /Users/example/play

      sharedFolders:
        - path: /Users/example/work/shared
        - path: "/Users/example/work/Library"
      """)
    let expected = ConfigDocument(
      settings: GlobalSettings(
        idleAfterSeconds: 240, attendedWaitLimitSeconds: 0, readingSecondsPer1000Tokens: 100, readingLimitSeconds: 3600,
        agentRunLimitSeconds: 60, roundingStepMinutes: 6, roundingMode: .none),
      clients: [
        client(
          "client-a", name: "Client A",
          BillingTerms(
            rate: amount(100), agentBilled: false, agentRate: amount(try #require(Decimal(string: "50.5"))),
            agentGrouping: .merged, attendedWaitBilled: false, attendedWaitLimitSeconds: 300, roundingStepMinutes: 1,
            roundingMode: RoundingMode.none),
          projects: [
            ConfigProject(id: "website", name: "Website", archived: false),
            ConfigProject(id: "app", name: "App", archived: true),
          ],
          folders: [
            ConfigFolder(path: "/Users/example/work/client-a", projectID: nil),
            ConfigFolder(path: "/Users/example/work/client-a/site", projectID: "website"),
          ]),
        client("client-b", name: "Client B", archived: true),
      ],
      ignoredFolders: ["/Users/example/play"],
      sharedFolders: [
        ConfigSharedFolder(path: "/Users/example/work/shared"),
        ConfigSharedFolder(path: "/Users/example/work/Library"),
      ], ignoredSites: [], ignoredApps: [], capture: .defaults)
    #expect(try readDocument(tree) == expected)
  }

  @Test func theVersionAloneIsTheEmptyConfiguration() throws {
    #expect(try readDocument(SampleYAML.tree("version: 1")) == Config.empty)
  }

  @Test(arguments: ["no", "1e3", "007", "true", "null", "~", "1.0", "2026-12-29"])
  func aTextIsReadAsItsCharacters(text: String) throws {
    let read = try readDocument(SampleYAML.tree("version: 1\nclients:\n  - id: a\n    name: \(text)"))
    #expect(read.clients.map(\.name) == [text])
  }

  @Test(arguments: ["1e3", "no", "007", "null", String(repeating: "a", count: 64)])
  func anIdentifierIsReadAsItsCharacters(id: String) throws {
    let read = try readDocument(SampleYAML.tree("version: 1\nclients:\n  - id: \(id)\n    name: A"))
    #expect(read.clients.map(\.id) == [id])
  }

  @Test(arguments: [
    ("100.1234", "100.1234"), ("\"100.1234\"", "100.1234"), ("100.00", "100"), ("0", "0"), ("0.0001", "0.0001"),
    ("0100", "100"), ("100.10", "100.1"),
    ("1234567890123456789012345678901234.5678", "1234567890123456789012345678901234.5678"),
  ])
  func aRateIsReadToItsFullValueAndWrittenAtIt(written: String, value: String) throws {
    let text = "version: 1\nclients:\n  - id: a\n    name: A\n    rate: \(written)\n    currency: EUR"
    let read = try readDocument(SampleYAML.tree(text))
    #expect(read.clients.first?.terms.rate == amount(try #require(Decimal(string: value))))
    #expect(read.clients.first?.terms.rate?.perHour.description == value)
    #expect(try Config.decode(Config.encode(read)) == read)
    guard case .map(let entries, _) = Config.write(read), case .list(let clients, _)? = entries.last?.value,
      case .map(let keys, _)? = clients.first
    else {
      Issue.record("no client was written")
      return
    }
    #expect(keys.first { $0.key == "rate" }?.value == .scalar(value, quoted: true, nil))
  }

  @Test(arguments: [120, 3600])
  func theEndsOfARangeAreAllowed(seconds: Int) throws {
    let read = try readDocument(SampleYAML.tree("version: 1\nsettings:\n  idleAfterSeconds: \(seconds)"))
    #expect(read.settings.idleAfterSeconds == seconds)
  }

  @Test func aNameIsCountedInUnicodeScalars() throws {
    let name = String(repeating: "👩‍💻", count: 33) + "a"
    let read = try readDocument(SampleYAML.tree("version: 1\nclients:\n  - id: a\n    name: \(name)"))
    #expect(read.clients.map(\.name) == [name])
  }

  @Test(arguments: ["/a", "/.config", "/a/..b", "/a/...", "/a b/ü", "/\u{301}a", "/Volumes/a:b"])
  func anAbsolutePathIsRead(path: String) throws {
    #expect(try readDocument(SampleYAML.tree("version: 1\nignoredFolders:\n  - \(path)")).ignoredFolders == [path])
  }

  @Test func sitesThatDifferInHostPortOrPathAndListsOfAnotherKindMayStandBesideEachOther() throws {
    let read = try readDocument(
      SampleYAML.tree(
        """
        version: 1
        clients:
          - id: a
            name: A
            sites:
              - host: code.example
              - host: code.example
                port: 443
              - host: code.example
                path: /a
              - host: code.example
                path: /A
              - host: www.code.example
                port: 65535
            apps:
              - bundle: com.example.x
        ignoredSites:
          - host: 127.0.0.1
            port: 1
        ignoredApps:
          - com.example.x.helper
        capture:
          excludedApps:
            - com.example.x
          excludedSites:
            - code.example
            - www.code.example
        """))
    #expect(
      read.clients.first?.sites.map(\.site.text) == [
        "code.example", "code.example:443", "code.example/a", "code.example/A", "www.code.example:65535",
      ])
    #expect(read.ignoredSites == [SitePattern(host: "127.0.0.1", port: 1, path: nil)])
    #expect(read.capture.excludedApps == ["com.example.x"])
    #expect(read.capture.excludedSites == ["code.example", "www.code.example"])
  }

  @Test func chromeTabsAloneIsNoIssue() throws {
    let read = try readDocument(SampleYAML.tree("version: 1\ncapture:\n  chromeTabs: true"))
    #expect(read.capture == CaptureSettings.defaults.replacing(chromeTabs: true))
  }

  @Test(arguments: ["capture:\n  windows: false", "capture:\n  chromeTabs: false\n  windows: false"])
  func captureWithDefaultsAloneIsTheEmptyConfigurationAndIsNotWritten(lines: String) throws {
    let read = try readDocument(SampleYAML.tree("version: 1\n\(lines)"))
    #expect(read == Config.empty)
    #expect(Config.write(read) == Config.write(Config.empty))
  }

  @Test func aHostAndABundleOfTheLargestLengthAreRead() throws {
    let host = String(repeating: "a", count: 253)
    let bundle = String(repeating: "B", count: 255)
    let path = "/" + String(repeating: "c", count: 1023)
    let read = try readDocument(
      SampleYAML.tree(
        "version: 1\nignoredSites:\n  - host: \(host)\n    path: \(path)\nignoredApps:\n  - \(bundle)"))
    #expect(read.ignoredSites == [SitePattern(host: host, port: nil, path: path)])
    #expect(read.ignoredApps == [bundle])
  }

  @Test func projectsOfTwoClientsMayShareAnIdentifier() throws {
    let projects = [ConfigProject(id: "website", name: "Website", archived: false)]
    let both = document([client("a", projects: projects), client("b", projects: projects)])
    #expect(try readDocument(Config.write(both)) == both)
  }
}
