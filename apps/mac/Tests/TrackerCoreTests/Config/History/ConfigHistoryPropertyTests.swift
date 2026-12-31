import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct ConfigHistoryPropertyTests {
  private static let days = (0...22).map { $0 == 0 ? "2025-12-31" : RandomConfigs<SeededGenerator>.day($0) }
  private static let folders = [
    "/", "/work", "/work/a", "/work/a/x", "/work/a/site", "/work/a/site/docs/y", "/work/ab", "/work/b/z", "/play/x",
  ]

  private struct Price: Equatable {
    let rate: Rate?
    let agentRate: Rate?
  }

  private func versions(_ seed: UInt64) -> [ConfigVersion] {
    var random = RandomConfigs(generator: SeededGenerator(seed: seed))
    return random.versions()
  }

  private func terms(_ clientID: String, in document: ConfigDocument) -> BillingTerms {
    document.clients.first { $0.id == clientID }?.terms ?? .defaults
  }

  private func price(_ clientID: String, in document: ConfigDocument) -> Price {
    let terms = terms(clientID, in: document)
    return Price(rate: terms.rate, agentRate: terms.agentRate ?? terms.rate)
  }

  /// The versions that count and give the client another price than the one before.
  private func priceChanges(_ clientID: String, _ versions: [ConfigVersion]) -> [ConfigVersion] {
    let counted = versions.filter { !$0.undone }
    let before = [Config.empty] + counted.map(\.document)
    return zip(counted, before).filter { version, before in
      let (new, old) = (terms(clientID, in: version.document), terms(clientID, in: before))
      return new.rate != old.rate || new.agentRate != old.agentRate
    }.map(\.0)
  }

  @Test(arguments: 0..<300 as Range<UInt64>)
  func onEveryDayThePriceComesFromOneVersion(seed: UInt64) {
    let versions = versions(seed)
    let history = ConfigHistory(versions: versions)
    for clientID in ["client-a", "client-b", "client-c"] {
      let changes = priceChanges(clientID, versions)
      for day in Self.days {
        let value = history.terms.value(clientID: clientID, on: day, settings: history.settings.value(on: day))
        let started = changes.filter { $0.appliesFrom <= day }.map { price(clientID, in: $0.document) }
        let allowed = started.isEmpty ? [Price(rate: nil, agentRate: nil)] : started
        #expect(allowed.contains(Price(rate: value.rate, agentRate: value.agentRate)), "\(clientID) on \(day)")
        #expect(value.rate?.currency == value.agentRate?.currency, "\(clientID) on \(day)")
      }
    }
  }

  /// The rule said the other way round: each version that has started lays its changes over the ones before it.
  private func laidOver<Value: Equatable>(
    _ versions: [ConfigVersion], on day: LocalDay, default defaultValue: Value, _ value: (ConfigDocument) -> Value
  ) -> Value {
    var before = Config.empty
    var result = defaultValue
    for version in versions where !version.undone {
      if version.appliesFrom <= day, value(version.document) != value(before) { result = value(version.document) }
      before = version.document
    }
    return result
  }

  private func expectedSettings(_ versions: [ConfigVersion], on day: LocalDay) -> GlobalSettings {
    func setting(_ defaultValue: Int, _ value: (GlobalSettings) -> Int) -> Int {
      laidOver(versions, on: day, default: defaultValue) { value($0.settings) }
    }
    return GlobalSettings(
      idleAfterSeconds: setting(180) { $0.idleAfterSeconds },
      attendedWaitLimitSeconds: setting(900) { $0.attendedWaitLimitSeconds },
      readingSecondsPer1000Tokens: setting(180) { $0.readingSecondsPer1000Tokens },
      readingLimitSeconds: setting(600) { $0.readingLimitSeconds },
      agentRunLimitSeconds: setting(7200) { $0.agentRunLimitSeconds },
      roundingStepMinutes: setting(15) { $0.roundingStepMinutes },
      roundingMode: laidOver(versions, on: day, default: .up) { $0.settings.roundingMode })
  }

  private func expectedTerms(
    _ clientID: String, _ versions: [ConfigVersion], on day: LocalDay, _ settings: GlobalSettings
  ) -> ResolvedTerms {
    func term<Value: Equatable>(_ defaultValue: Value, _ value: (BillingTerms) -> Value) -> Value {
      laidOver(versions, on: day, default: defaultValue) { value(terms(clientID, in: $0)) }
    }
    let price = term(Price(rate: nil, agentRate: nil)) { Price(rate: $0.rate, agentRate: $0.agentRate) }
    return ResolvedTerms(
      rate: price.rate, agentBilled: term(true) { $0.agentBilled }, agentRate: price.agentRate ?? price.rate,
      agentGrouping: term(.separate) { $0.agentGrouping }, attendedWaitBilled: term(true) { $0.attendedWaitBilled },
      attendedWaitLimitSeconds: term(nil) { $0.attendedWaitLimitSeconds } ?? settings.attendedWaitLimitSeconds,
      roundingStepMinutes: term(nil) { $0.roundingStepMinutes } ?? settings.roundingStepMinutes,
      roundingMode: term(nil) { $0.roundingMode } ?? settings.roundingMode)
  }

  private func rule(for path: String, in document: ConfigDocument) -> Target? {
    if document.ignoredFolders.contains(path) { return .ignored }
    for client in document.clients {
      for folder in client.folders where folder.path == path {
        return .client(clientID: client.id, projectID: folder.projectID)
      }
    }
    return document.sharedFolders.contains { $0.path == path } ? .unassigned : nil
  }

  private func parents(of folder: String) -> [String] {
    let names = folder.split(separator: "/")
    return (0...names.count).reversed().map { "/" + names.prefix($0).joined(separator: "/") }
  }

  @Test(arguments: 0..<300 as Range<UInt64>)
  func everyValueIsThatOfTheLatestChangeThatHasStarted(seed: UInt64) {
    let versions = versions(seed)
    expectValues(of: ConfigHistory(versions: versions), versions)
  }

  /// The latest change moved and left out, with none to three versions that change no value above it.
  @Test(arguments: 0..<300 as Range<UInt64>)
  func theLatestChangeMovesAndGoesAsTheSimpleCalculationSays(seed: UInt64) throws {
    var random = RandomConfigs(generator: SeededGenerator(seed: seed))
    var versions = random.versions()
    guard let last = versions.last(where: { !$0.undone }) else { return }
    for number in (versions.count + 1)..<(versions.count + 1 + random.integer(0...3)) {
      versions.append(
        version(
          number, reordered(last.document), from: RandomConfigs<SeededGenerator>.day(random.integer(1...20)),
          undone: random.chance(20)))
    }
    let history = ConfigHistory(versions: versions)
    let latest = try #require(latestChange(versions))
    for day in ["2025-12-31", RandomConfigs<SeededGenerator>.day(random.integer(1...20)), "2026-01-22"] {
      let moved = versions.map { $0.version == latest ? changed($0, day: day) : $0 }
      #expect(history.movingLatestChange(to: day) == ConfigHistory(versions: moved))
      expectValues(of: history.movingLatestChange(to: day), moved)
    }
    expectValues(of: history.withoutLatestChange(), versions.filter { $0.version < latest })
  }

  private func reordered(_ document: ConfigDocument) -> ConfigDocument {
    ConfigDocument(
      settings: document.settings, clients: document.clients.reversed(),
      ignoredFolders: document.ignoredFolders.reversed(), sharedFolders: document.sharedFolders.reversed(),
      ignoredSites: document.ignoredSites, ignoredApps: document.ignoredApps, capture: document.capture)
  }

  private func changed(_ version: ConfigVersion, day: LocalDay) -> ConfigVersion {
    ConfigVersion(
      version: version.version, document: version.document, origin: version.origin, acceptedAt: version.acceptedAt,
      appliesFrom: day, undone: version.undone)
  }

  /// The highest version that counts and differs from the one before it in more than the order.
  private func latestChange(_ versions: [ConfigVersion]) -> Int? {
    let counted = versions.filter { !$0.undone }
    return zip(counted, [Config.empty] + counted.map(\.document))
      .filter { $0.document != $1 && $0.document != reordered($1) }.last?.0.version
  }

  private func expectValues(of history: ConfigHistory, _ versions: [ConfigVersion]) {
    for day in Self.days {
      let settings = history.settings.value(on: day)
      #expect(settings == expectedSettings(versions, on: day), "\(day)")
      for clientID in ["client-a", "client-b", "client-c"] {
        let value = history.terms.value(clientID: clientID, on: day, settings: settings)
        #expect(value == expectedTerms(clientID, versions, on: day, settings), "\(clientID) on \(day)")
      }
      for folder in Self.folders {
        let rules = parents(of: folder).lazy.compactMap { path in
          laidOver(versions, on: day, default: nil) { rule(for: path, in: $0) }
            .map { FolderRule(path: path, target: $0) }
        }
        let expected = rules.first
        #expect(history.rule(folder: folder, on: day) == expected, "\(folder) on \(day)")
        #expect(history.target(folder: folder, on: day) == expected?.target ?? .unassigned, "\(folder) on \(day)")
      }
    }
  }
}
