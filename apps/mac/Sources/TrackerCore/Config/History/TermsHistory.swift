/// The billing terms of every client over all days.
public struct TermsHistory: Sendable {
  private let clients: [String: ClientTermsHistory]

  init(versions: [FromDay<ConfigDocument>]) {
    let terms = versions.map { version in
      let byClient = Dictionary(version.value.clients.map { ($0.id, $0.terms) }, uniquingKeysWith: { $1 })
      return FromDay(startDay: version.startDay, value: byClient)
    }
    let clientIDs = Set(terms.flatMap(\.value.keys))
    clients = clientIDs.reduce(into: [:]) { clients, id in
      clients[id] = ClientTermsHistory(
        versions: terms.map { FromDay(startDay: $0.startDay, value: $0.value[id] ?? .defaults) })
    }
  }

  /// `settings` are the global settings of that day, for what the client leaves to them.
  public func value(clientID: String, on day: LocalDay, settings: GlobalSettings) -> ResolvedTerms {
    let terms = clients[clientID]?.value(on: day) ?? .defaults
    return ResolvedTerms(
      rate: terms.rate,
      agentBilled: terms.agentBilled,
      agentRate: terms.agentRate ?? terms.rate,
      agentGrouping: terms.agentGrouping,
      attendedWaitBilled: terms.attendedWaitBilled,
      attendedWaitLimitSeconds: terms.attendedWaitLimitSeconds ?? settings.attendedWaitLimitSeconds,
      roundingStepMinutes: terms.roundingStepMinutes ?? settings.roundingStepMinutes,
      roundingMode: terms.roundingMode ?? settings.roundingMode)
  }
}

private struct ClientTermsHistory: Sendable {
  /// Rate, currency and agent rate are one value, so that those of a day always come from one version.
  private struct Price: Equatable {
    let rate: Rate?
    let agentRate: Rate?

    init(_ terms: BillingTerms) {
      rate = terms.rate
      agentRate = terms.agentRate
    }
  }

  private let price: DatedValue<Price>
  private let agentBilled: DatedValue<Bool>
  private let agentGrouping: DatedValue<AgentGrouping>
  private let attendedWaitBilled: DatedValue<Bool>
  private let attendedWaitLimitSeconds: DatedValue<Int?>
  private let roundingStepMinutes: DatedValue<Int?>
  private let roundingMode: DatedValue<RoundingMode?>

  init(versions: [FromDay<BillingTerms>]) {
    price = DatedValue(
      defaultValue: Price(.defaults),
      versions: versions.map { FromDay(startDay: $0.startDay, value: Price($0.value)) })
    agentBilled = DatedValue(ConfigFields.Terms.agentBilled, in: versions)
    agentGrouping = DatedValue(ConfigFields.Terms.agentGrouping, in: versions)
    attendedWaitBilled = DatedValue(ConfigFields.Terms.attendedWaitBilled, in: versions)
    attendedWaitLimitSeconds = DatedValue(ConfigFields.Terms.attendedWaitLimitSeconds, in: versions)
    roundingStepMinutes = DatedValue(ConfigFields.Terms.roundingStepMinutes, in: versions)
    roundingMode = DatedValue(ConfigFields.Terms.roundingMode, in: versions)
  }

  func value(on day: LocalDay) -> BillingTerms {
    let price = price.value(on: day)
    return BillingTerms(
      rate: price.rate,
      agentBilled: agentBilled.value(on: day),
      agentRate: price.agentRate,
      agentGrouping: agentGrouping.value(on: day),
      attendedWaitBilled: attendedWaitBilled.value(on: day),
      attendedWaitLimitSeconds: attendedWaitLimitSeconds.value(on: day),
      roundingStepMinutes: roundingStepMinutes.value(on: day),
      roundingMode: roundingMode.value(on: day))
  }
}
