public enum CaptureSource: Sendable, Equatable {
  case windows, chromeTabs
}

public enum CaptureWideningKind: Sendable, Equatable {
  case source(CaptureSource)
  case app(bundleID: String)
  case site(host: String)
}

public struct CaptureWidening: Sendable, Equatable {
  public let version: Int
  public let acceptedAt: Int64
  public let change: ConfigChange
  public let kind: CaptureWideningKind

  /// Nil when the change widens nothing.
  public init?(version: Int, acceptedAt: Int64, change: ConfigChange) {
    guard let kind = change.captureWidening else { return nil }
    self.version = version
    self.acceptedAt = acceptedAt
    self.change = change
    self.kind = kind
  }
}

extension ConfigHistory {
  /// Every change that widened what is recorded, of the versions above `reviewed` that came from the file and are not
  /// undone, the oldest first. An exclusion that goes is not among them while the version still excludes its app or site.
  public func captureWidenings(above reviewed: Int) -> [CaptureWidening] {
    countedWithEarlier
      .filter { $0.version > reviewed && $0.origin == .file && $0.document.capture != $1.capture }
      .flatMap { version, before in
        let capture = version.document.capture
        let (apps, sites) = (capture.appExclusions, capture.siteExclusions)
        return Config.changes(from: before, to: version.document)
          .compactMap { CaptureWidening(version: version.version, acceptedAt: version.acceptedAt, change: $0) }
          .filter { widening in
            switch widening.kind {
            case .source: true
            case .app(let bundleID): !apps.cover(bundleID)
            case .site(let host): !sites.cover(host)
            }
          }
      }
  }
}
