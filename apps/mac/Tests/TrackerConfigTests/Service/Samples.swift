import CryptoKit
import Foundation
import TrackerConfig
import TrackerCore

let today: LocalDay = "2026-05-05"

/// One client with this rate, and a second one when asked for.
func sample(rate: Decimal, folder: String? = nil, second: Bool = false) -> ConfigDocument {
  func client(_ id: String, _ name: String, _ rate: Rate?, _ folders: [ConfigFolder]) -> ConfigClient {
    let terms = BillingTerms(
      rate: rate, agentBilled: true, agentRate: nil, agentGrouping: .separate, attendedWaitBilled: true,
      attendedWaitLimitSeconds: nil, roundingStepMinutes: nil, roundingMode: nil)
    return ConfigClient(
      id: id, name: name, archived: false, terms: terms, projects: [], folders: folders,
      sites: [], apps: [])
  }
  let first = client(
    "client-a", "Client A", Rate(perHour: rate, currency: "EUR"),
    folder.map { [ConfigFolder(path: $0, projectID: nil)] } ?? [])
  return ConfigDocument(
    settings: .defaults, clients: [first] + (second ? [client("client-b", "Client B", nil, [])] : []),
    ignoredFolders: [], sharedFolders: [], ignoredSites: [], ignoredApps: [], capture: .defaults)
}

/// Of the first client in `sample`.
func rate(in history: ConfigHistory, on day: LocalDay) -> Decimal? {
  history.terms.value(clientID: "client-a", on: day, settings: history.settings.value(on: day)).rate?.perHour
}

let emptyText = "# yaml-language-server: $schema=./config.schema.json\nversion: 1\n"

/// What the app writes for the document.
func appText(_ document: ConfigDocument) -> String {
  YAMLConfigCodec.write(Config.write(document), firstLine: "# yaml-language-server: $schema=./config.schema.json")
}

/// The same values as `sample`, in the layout of a person.
func handText(rate: String, folder: String? = nil, second: Bool = false, note: String = "by hand") -> String {
  """
  # \(note)
  version: 1

  clients:
    - id: client-a
      name: Client A      # the first
      currency: EUR
      rate: "\(rate)"

  """ + (folder.map { "    folders:\n      - path: \($0)\n" } ?? "")
    + (second ? "  - {id: client-b, name: Client B}\n" : "")
}

extension ConfigService {
  func restoreShownFile() async throws -> RestoreResult {
    try await restoreFile(replacing: overview.invalidFile)
  }
}

let brokenText = "version: 1\nclients:\n  - id: client-a\n    name: \"Client"

func sha(_ text: String) -> String {
  SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
}

func identity(size: Int64) -> FileIdentity {
  FileIdentity(device: 1, number: 1, size: size, modifiedSeconds: 0, modifiedNanoseconds: 0)
}

func rateChange(_ before: String?, _ after: String?) -> ConfigChange {
  ConfigChange(path: "/clients/client-a/rate", before: before, after: after)
}
