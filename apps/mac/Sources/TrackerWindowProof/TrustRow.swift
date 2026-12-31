struct TrustRow {
  enum Step {
    case ask, rememberFirstTrust, awaitRebuild, survived, lost
  }

  private static let secondsToAllow = 300

  let bundle: SignedBundle
  let folder: ProofFolder
  let system: ProofSystem

  static func step(isTrusted: Bool, trustedBuild: String?, build: String) -> Step {
    switch (isTrusted, trustedBuild) {
    case (false, nil): .ask
    case (true, nil): .rememberFirstTrust
    case (true, build): .awaitRebuild
    case (true, _): .survived
    case (false, _): .lost
    }
  }

  func run() async throws -> RowResult {
    let isTrusted = system.isTrusted(false)
    guard let certificate = bundle.certificate else {
      return result(
        .skipped, "For comparison: signed ad hoc, this build \(isTrusted ? "was trusted" : "was not trusted")")
    }
    let current = FirstTrust(
      build: bundle.build, identifier: bundle.identifier, certificateHash: certificate.hash)
    let stored = try folder.firstTrust()
    let first = stored.flatMap { $0.isOfSameApp(as: current) ? $0 : nil }
    let startsAnew = stored != nil && first == nil
    let reason = startsAnew ? "Started anew, because the identifier or the certificate changed. " : ""

    switch Self.step(isTrusted: isTrusted, trustedBuild: first?.build, build: bundle.build) {
    case .ask:
      guard try await isAllowed() else {
        return result(.skipped, "\(reason)Not allowed within \(Self.secondsToAllow / 60) minutes. Run again")
      }
      fallthrough
    case .rememberFirstTrust:
      try folder.remember(current)
      return result(.skipped, "\(reason)Trusted for the first time. Run again")
    case .awaitRebuild: return result(.skipped, "Trusted, but this is the build that was allowed. Run again")
    case .survived: return result(.passed, "Trusted after a rebuild, without being asked")
    case .lost: return result(.failed, "Not trusted after a rebuild. Remove trust.json to start over")
    }
  }

  private func isAllowed() async throws -> Bool {
    if system.isTrusted(true) { return true }
    for _ in 0..<Self.secondsToAllow {
      try await system.pauseOneSecond()
      if system.isTrusted(false) { return true }
    }
    return false
  }

  private func result(_ outcome: RowOutcome, _ seen: String) -> RowResult {
    RowResult(row: .permissionSurvives, outcome: outcome, seen: seen)
  }
}

extension FirstTrust {
  fileprivate func isOfSameApp(as other: FirstTrust) -> Bool {
    identifier == other.identifier && certificateHash == other.certificateHash
  }
}
