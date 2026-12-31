/// Why an observation is not valid.
public enum ObservationProblem: Error, Equatable {
  case sourceDoesNotGiveKind, missingSession, noSessionFact, timeOutOfRange, countOutOfRange, windowOutOfRange,
    unexpectedSession
}

enum ObservationLimits {
  /// Milliseconds since 1970 in UTC, to the end of the year 9999.
  static let time: ClosedRange<Int64> = 0...253_402_300_799_999
  static let count = 0...1_000_000_000
}

extension Observation {
  /// The rules every observation keeps beyond its types. Decoding applies them; whoever builds one calls this before
  /// it is stored.
  public func validate() throws(ObservationProblem) {
    guard data.kind.sources.contains(source) else { throw .sourceDoesNotGiveKind }
    guard sessionID != nil || !data.kind.concernsSession else { throw .missingSession }
    try Self.check(time: at)

    switch data {
    case .sessionSeen(let facts):
      guard facts != SessionFacts() else { throw .noSessionFact }
      if let createdAt = facts.createdAt { try Self.check(time: createdAt) }
    case .resultViewed(let time), .inputMinute(let time):
      try Self.check(time: time)
    case .responseFinished(let count), .spoolDropped(let count, _):
      guard ObservationLimits.count.contains(count) else { throw .countOutOfRange }
    case .windowFront(let front):
      guard sessionID == nil else { throw .unexpectedSession }
      if case .shown(let window) = front { try Self.check(window: window) }
    case .sessionRemoved, .promptSent, .runStarted, .runAlive, .runEnded, .ownerAsked, .ownerAnswered, .viewChanged,
      .viewAlive, .viewClosed, .spoolOpened, .spoolClosed, .screenLocked, .screenUnlocked, .systemSlept, .systemWoke,
      .timezoneChanged, .pinStarted, .pinEnded:
      break
    }
  }

  private static func check(time: Int64) throws(ObservationProblem) {
    guard ObservationLimits.time.contains(time) else { throw .timeOutOfRange }
  }

  private static func check(window: ShownWindow) throws(ObservationProblem) {
    let isInRange =
      isName(window.app, upTo: WindowPrivacy.identifierLimit)
      && (window.appName?.count ?? 0) <= WindowPrivacy.identifierLimit
      && (window.title?.count ?? 0) <= WindowPrivacy.titleLimit
      && window.document.map(WindowPrivacy.isStorablePath) ?? (window.documentKind == nil)
      && window.address.map(isInRange) ?? true
      && window.webApp.map { isInRange($0) && window.hasNothingBesideItsWebApp } ?? true
    guard isInRange else { throw .windowOutOfRange }
  }

  private static func isName(_ text: String, upTo limit: Int) -> Bool {
    !text.isEmpty && text.count <= limit
  }

  private static func isInRange(_ address: WebAddress) -> Bool {
    isName(address.scheme, upTo: WebAddress.schemeLimit)
      && address.host.map { isName($0, upTo: WebAddress.hostLimit) } ?? true
      && address.port.map(WebAddress.portRange.contains) ?? true
      && address.path.map(isStorableAddressPath) ?? true
  }

  private static func isStorableAddressPath(_ path: String) -> Bool {
    path.count <= WindowPrivacy.pathLimit && !path.contains { $0 == "?" || $0 == "#" }
  }

  private static func isInRange(_ webApp: WebAppOrigin) -> Bool {
    isName(webApp.parent, upTo: WindowPrivacy.identifierLimit) && isName(webApp.host, upTo: WebAddress.hostLimit)
  }
}

extension ShownWindow {
  fileprivate var hasNothingBesideItsWebApp: Bool { title == nil && document == nil && address == nil }
}
