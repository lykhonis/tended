/// Time without a client, within the range. The two are never added.
public struct UnassignedTime: Sendable, Equatable, Codable {
  /// Attention and attended wait on turns without a client, and time at the Mac with no session in front.
  public let attentionSeconds: Int
  /// Agent runs without a client, those of an automation left out. A moment counts once.
  public let agentSeconds: Int

  public init(attentionSeconds: Int, agentSeconds: Int) {
    self.attentionSeconds = attentionSeconds
    self.agentSeconds = agentSeconds
  }

  /// Time elsewhere has no client either, so its target says it all.
  init(attention: [AttentionSegment], agentRuns: [AgentRun]) {
    let running = Stretches<Void>(agentRuns.filter { $0.target == .unassigned && !$0.automation }.map(\.range))
    self.init(
      attentionSeconds: Self.seconds(attention.filter { $0.target == .unassigned }.map(\.range)),
      agentSeconds: Self.seconds(running.stretches.map(\.range)))
  }

  private static func seconds(_ ranges: [TimeRange]) -> Int {
    Int(ranges.reduce(0) { $0 + $1.end - $1.start } / 1000)
  }
}
