import TrackerFiles

public protocol FolderWatching: Sendable {
  /// Gives an element after files in the folder changed, from the moment of the call until the stream is cancelled.
  /// Changes that come while the last element is not yet taken give one more.
  func changes() throws -> AsyncStream<Void>
}

/// Watches the folder on disk. It must be there when the watch starts; it can go and come back later.
public struct FolderWatcher: FolderWatching {
  private let events: FolderEvents

  public init(folder: String) {
    events = FolderEvents(folder: folder)
  }

  public func changes() throws -> AsyncStream<Void> {
    try events.stream(bufferingPolicy: .bufferingNewest(1)) { _, changes in changes.yield() }
  }
}
