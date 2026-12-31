import Foundation
import TrackerCore

func amount(_ perHour: Decimal, _ currency: String = "EUR") -> Rate {
  Rate(perHour: perHour, currency: currency)
}

extension GlobalSettings {
  func with(idleAfterSeconds: Int? = nil, roundingMode: RoundingMode? = nil) -> GlobalSettings {
    GlobalSettings(
      idleAfterSeconds: idleAfterSeconds ?? self.idleAfterSeconds, attendedWaitLimitSeconds: attendedWaitLimitSeconds,
      readingSecondsPer1000Tokens: readingSecondsPer1000Tokens, readingLimitSeconds: readingLimitSeconds,
      agentRunLimitSeconds: agentRunLimitSeconds, roundingStepMinutes: roundingStepMinutes,
      roundingMode: roundingMode ?? self.roundingMode)
  }
}

func terms(
  _ rate: Rate? = nil, agentRate: Rate? = nil, agentBilled: Bool = true, agentGrouping: AgentGrouping = .separate,
  attendedWaitBilled: Bool = true, attendedWaitLimitSeconds: Int? = nil, roundingStepMinutes: Int? = nil,
  roundingMode: RoundingMode? = nil
) -> BillingTerms {
  BillingTerms(
    rate: rate, agentBilled: agentBilled, agentRate: agentRate, agentGrouping: agentGrouping,
    attendedWaitBilled: attendedWaitBilled, attendedWaitLimitSeconds: attendedWaitLimitSeconds,
    roundingStepMinutes: roundingStepMinutes, roundingMode: roundingMode)
}

func client(
  _ id: String, name: String? = nil, archived: Bool = false, _ terms: BillingTerms = .defaults,
  projects: [ConfigProject] = [], folders: [ConfigFolder] = []
) -> ConfigClient {
  ConfigClient(
    id: id, name: name ?? "Name of \(id)", archived: archived, terms: terms, projects: projects, folders: folders,
    sites: [], apps: [])
}

func document(
  settings: GlobalSettings = .defaults, _ clients: [ConfigClient] = [], ignoredFolders: [String] = [],
  sharedFolders: [String] = []
) -> ConfigDocument {
  ConfigDocument(
    settings: settings, clients: clients, ignoredFolders: ignoredFolders,
    sharedFolders: sharedFolders.map { ConfigSharedFolder(path: $0) },
    ignoredSites: [], ignoredApps: [], capture: .defaults)
}

func version(
  _ number: Int, _ document: ConfigDocument, from day: LocalDay, undone: Bool = false
) -> ConfigVersion {
  ConfigVersion(
    version: number, document: document, origin: .file, acceptedAt: Int64(number), appliesFrom: day, undone: undone)
}
