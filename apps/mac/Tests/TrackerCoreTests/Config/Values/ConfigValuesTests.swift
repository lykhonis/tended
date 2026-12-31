import Foundation
import Testing
import TrackerCore

@Suite struct ConfigValuesTests {
  private let rate = Rate(perHour: Decimal(string: "100.1234") ?? 0, currency: "EUR")
  private let terms = BillingTerms(
    rate: Rate(perHour: 90, currency: "EUR"), agentBilled: false,
    agentRate: Rate(perHour: 40, currency: "EUR"), agentGrouping: .merged, attendedWaitBilled: true,
    attendedWaitLimitSeconds: 300, roundingStepMinutes: 6, roundingMode: .nearest)
  private let settings = GlobalSettings(
    idleAfterSeconds: 200, attendedWaitLimitSeconds: 500, readingSecondsPer1000Tokens: 100,
    readingLimitSeconds: 400, agentRunLimitSeconds: 3600, roundingStepMinutes: 10, roundingMode: .none)

  private var document: ConfigDocument {
    ConfigDocument(
      settings: settings,
      clients: [
        ConfigClient(
          id: "client-a", name: "Client A", archived: false, terms: terms,
          projects: [ConfigProject(id: "project-a", name: "Project A", archived: true)],
          folders: [
            ConfigFolder(path: "/work/a", projectID: "project-a"), ConfigFolder(path: "/work/b", projectID: nil),
          ], sites: [], apps: []
        )
      ],
      ignoredFolders: ["/work/ignored"], sharedFolders: [], ignoredSites: [], ignoredApps: [], capture: .defaults)
  }

  private func roundTrip<Value: Codable & Equatable>(_ value: Value) throws -> Value {
    try JSONDecoder().decode(Value.self, from: JSONEncoder().encode(value))
  }

  @Test func aRateKeepsItsFullValue() throws {
    #expect(try roundTrip(rate) == rate)
    #expect(try roundTrip(rate).perHour == Decimal(string: "100.1234"))
  }

  @Test func aTargetKeepsEachCase() throws {
    let targets: [Target] = [
      .client(clientID: "client-a", projectID: "project-a"), .client(clientID: "client-b", projectID: nil), .ignored,
      .unassigned,
    ]
    for target in targets {
      #expect(try roundTrip(target) == target)
    }
  }

  @Test func everyValueIsEqualToItselfAfterJSON() throws {
    #expect(
      try roundTrip(Money(amount: Decimal(string: "12.34") ?? 0, currency: "EUR"))
        == Money(amount: Decimal(string: "12.34") ?? 0, currency: "EUR"))
    #expect(try roundTrip(settings) == settings)
    #expect(try roundTrip(terms) == terms)
    let resolved = ResolvedTerms(
      rate: rate, agentBilled: true, agentRate: nil, agentGrouping: .separate, attendedWaitBilled: false,
      attendedWaitLimitSeconds: 1, roundingStepMinutes: 15, roundingMode: .up)
    #expect(try roundTrip(resolved) == resolved)
    #expect(try roundTrip(document) == document)
    let change = ConfigChange(path: "/clients/client-a/rate", before: nil, after: "90")
    #expect(try roundTrip(change) == change)
    let version = ConfigVersion(
      version: 3, document: document, origin: .file, acceptedAt: 1_000, appliesFrom: "2026-12-01", undone: true)
    #expect(try roundTrip(version) == version)
    let references = ConfigReferences(clientIDs: ["client-a"], projectIDs: ["client-a": ["project-a"]])
    #expect(try roundTrip(references) == references)
    #expect(try roundTrip(AgentGrouping.merged) == .merged)
    #expect(try roundTrip(RoundingMode.nearest) == .nearest)
    #expect(try roundTrip(ConfigOrigin.app) == .app)
    let day: LocalDay = "2026-12-29"
    #expect(try roundTrip(day) == day)
  }
}
