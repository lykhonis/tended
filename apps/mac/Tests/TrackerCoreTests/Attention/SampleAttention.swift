import TrackerCore

/// A segment without its evidence.
struct Row: Equatable, CustomStringConvertible {
  let range: TimeRange
  let reason: AttentionReason
  let kind: AttentionKind
  let session: String?
  let target: Target
  let basis: Basis

  init(
    _ start: Moment, _ end: Moment, _ reason: AttentionReason, _ session: String? = nil,
    _ target: Target = .unassigned, kind: AttentionKind = .active, basis: Basis = .observed
  ) {
    range = stretch(start, end)
    self.reason = reason
    self.kind = kind
    self.session = session
    self.target = target
    self.basis = basis
  }

  init(_ segment: AttentionSegment) {
    self.init(segment, range: segment.range)
  }

  private init(_ segment: AttentionSegment, range: TimeRange) {
    self.range = range
    reason = segment.reason
    kind = segment.kind
    session = segment.sessionID
    target = segment.target
    basis = segment.basis
  }

  static func wait(
    _ start: Moment, _ end: Moment, _ session: String?, _ target: Target, basis: Basis = .observed
  ) -> Row {
    Row(start, end, basis == .observed ? .attendedWait : .estimated, session, target, kind: .attendedWait, basis: basis)
  }

  static func elsewhere(_ start: Moment, _ end: Moment) -> Row {
    Row(start, end, .elsewhere, kind: .elsewhere)
  }

  static func estimated(_ start: Moment, _ end: Moment, _ session: String, _ target: Target) -> Row {
    Row(start, end, .estimated, session, target, basis: .estimated)
  }

  /// One row for touching segments that say the same on different evidence.
  func joined(with segment: AttentionSegment) -> Row? {
    let joined = Row(segment, range: TimeRange(start: range.start, end: segment.range.end))
    let next = Row(segment, range: range)
    return range.end == segment.range.start && next == self ? joined : nil
  }

  var description: String {
    func clock(_ moment: Int64) -> String {
      let seconds = moment / 1000 % 86_400
      return "\(seconds / 3600):\(seconds / 60 % 60):\(seconds % 60)"
    }
    return "\(clock(range.start))-\(clock(range.end)) \(reason) \(kind) \(session ?? "-") \(target) \(basis)"
  }
}

extension [AttentionSegment] {
  var rows: [Row] {
    reduce(into: []) { rows, segment in
      if let joined = rows.last?.joined(with: segment) {
        rows[rows.count - 1] = joined
      } else {
        rows.append(Row(segment))
      }
    }
  }
}

extension GlobalSettings {
  static func attention(
    idle: Int = defaults.idleAfterSeconds, wait: Int = defaults.attendedWaitLimitSeconds,
    reading: Int = defaults.readingSecondsPer1000Tokens, readingLimit: Int = defaults.readingLimitSeconds
  ) -> GlobalSettings {
    GlobalSettings(
      idleAfterSeconds: idle, attendedWaitLimitSeconds: wait, readingSecondsPer1000Tokens: reading,
      readingLimitSeconds: readingLimit, agentRunLimitSeconds: defaults.agentRunLimitSeconds,
      roundingStepMinutes: defaults.roundingStepMinutes, roundingMode: defaults.roundingMode)
  }
}
