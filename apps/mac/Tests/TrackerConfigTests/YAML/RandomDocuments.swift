import Foundation
import TrackerCore

/// Valid documents whose texts are hard for YAML.
struct RandomDocuments<Generator: RandomNumberGenerator> {
  var generator: Generator

  private static var texts: [String] {
    [
      "no", "1e3", "~", "a: b", "a #b", "# a", " a", "  a  ", "- a", "? a", "a:", "'", "\"", "\\", "a\\", "*a", "&a",
      "!a", "%a", "@a", "`a", "| a", "> a", "[a", "{a: b}", ",", "---", "...", "<<", "=", "ü", "日本", "👩‍💻", "e\u{301}",
      "\u{A0}", "\u{E000}", "x" + String(repeating: " y", count: 20),
    ]
  }

  mutating func integer(_ range: ClosedRange<Int>) -> Int {
    Int.random(in: range, using: &generator)
  }

  mutating func text() -> String {
    (0..<integer(1...2)).map { _ in Self.texts.randomElement(using: &generator) ?? "" }.joined()
  }

  mutating func document() -> ConfigDocument {
    let clients = (0..<integer(0...4)).map { number in
      let rate = integer(0...1) == 0 ? Rate(perHour: Decimal(integer(0...999_999)) / 100, currency: "EUR") : nil
      let terms = BillingTerms(
        rate: rate, agentBilled: integer(0...1) == 0, agentRate: nil,
        agentGrouping: integer(0...1) == 0 ? .merged : .separate, attendedWaitBilled: true,
        attendedWaitLimitSeconds: integer(0...1) == 0 ? integer(0...7200) : nil, roundingStepMinutes: nil,
        roundingMode: nil)
      return ConfigClient(
        id: "client-\(number)", name: "\(text())\(number)", archived: integer(0...1) == 0, terms: terms,
        projects: [ConfigProject(id: "1e3", name: text(), archived: false)],
        folders: [ConfigFolder(path: "/\(number)/\(text())", projectID: integer(0...1) == 0 ? "1e3" : nil)],
        sites: (0..<integer(0...2)).map {
          ConfigSite(site: site("site-\($0).client-\(number).example"), projectID: integer(0...1) == 0 ? "1e3" : nil)
        },
        apps: (0..<integer(0...2)).map {
          ConfigApp(
            bundleID: "com.Example.client-\(number).App\($0)", projectID: integer(0...1) == 0 ? "1e3" : nil)
        })
    }
    let settings = GlobalSettings(
      idleAfterSeconds: integer(120...3600), attendedWaitLimitSeconds: 600, readingSecondsPer1000Tokens: 180,
      readingLimitSeconds: 600, agentRunLimitSeconds: 7200, roundingStepMinutes: 15, roundingMode: .up)
    return ConfigDocument(
      settings: settings, clients: clients, ignoredFolders: (0..<integer(0...3)).map { "/ignored/\($0)/\(text())" },
      sharedFolders: (0..<integer(0...3)).map { ConfigSharedFolder(path: "/shared/\($0)/\(text())") },
      ignoredSites: (0..<integer(0...2)).map { site("ignored-\($0).example") },
      ignoredApps: (0..<integer(0...2)).map { "com.example.ignored\($0)" }, capture: capture())
  }

  private mutating func site(_ host: String) -> SitePattern {
    SitePattern(
      host: host, port: integer(0...1) == 0 ? integer(1...65_535) : nil,
      path: integer(0...1) == 0 ? "/\(textOfAPath())/x" : nil)
  }

  private mutating func textOfAPath() -> String {
    String(String.UnicodeScalarView(text().unicodeScalars.filter { $0 != "?" && $0 != "#" }))
  }

  private mutating func capture() -> CaptureSettings {
    CaptureSettings(
      windows: integer(0...1) == 0, chromeTabs: integer(0...1) == 0,
      excludedApps: (0..<integer(0...2)).map { "com.example.Excluded-\($0)" },
      excludedSites: (0..<integer(0...2)).map { "1e\($0)" })
  }
}
