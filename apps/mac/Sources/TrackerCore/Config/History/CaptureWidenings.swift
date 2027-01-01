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
  /// undone, the oldest first.
  public func captureWidenings(above reviewed: Int) -> [CaptureWidening] {
    countedWithEarlier
      .filter { $0.version > reviewed && $0.origin == .file && $0.document.capture != $1.capture }
      .flatMap { version, before in
        Config.changes(from: before, to: version.document)
          .compactMap { CaptureWidening(version: version.version, acceptedAt: version.acceptedAt, change: $0) }
      }
  }
}
