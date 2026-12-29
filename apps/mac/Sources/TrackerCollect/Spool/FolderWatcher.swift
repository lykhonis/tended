import CoreServices
import Foundation

public protocol FolderWatching: Sendable {
  /// Gives an element after files in the folder changed, from the moment of the call until the stream is cancelled.
  /// Changes that come while the last element is not yet taken give one more.
  func changes() throws -> AsyncStream<Void>
}

public struct FolderWatchError: Error, Equatable {
  public let folder: String
}

/// Watches with a file-level FSEvents stream, which also reports a line appended to an existing file. The folder must
/// be there when the watch starts; it can go and come back later.
public struct FolderWatcher: FolderWatching {
  private static let latencySeconds: CFTimeInterval = 0.2

  private let folder: String

  public init(folder: String) {
    self.folder = folder
  }

  public func changes() throws -> AsyncStream<Void> {
    let (changes, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    guard let events = createStream(reportingTo: continuation) else { throw FolderWatchError(folder: folder) }
    FSEventStreamSetDispatchQueue(events, DispatchQueue(label: "folder-watcher"))
    guard FSEventStreamStart(events) else {
      FSEventStreamInvalidate(events)
      FSEventStreamRelease(events)
      throw FolderWatchError(folder: folder)
    }
    // Only this closure uses the stream from here on, and it runs once.
    nonisolated(unsafe) let running = events
    continuation.onTermination = { _ in
      FSEventStreamStop(running)
      FSEventStreamInvalidate(running)
      FSEventStreamRelease(running)
    }
    return changes
  }

  private func createStream(reportingTo continuation: AsyncStream<Void>.Continuation) -> FSEventStreamRef? {
    let target = Unmanaged.passRetained(Target(continuation))
    // The stream takes over the retained target and releases it with itself.
    var context = FSEventStreamContext(
      version: 0, info: target.toOpaque(), retain: nil,
      release: { info in
        guard let info else { return }
        Unmanaged<Target>.fromOpaque(info).release()
      }, copyDescription: nil)
    let events = FSEventStreamCreate(
      nil,
      { _, info, _, _, _, _ in
        guard let info else { return }
        Unmanaged<Target>.fromOpaque(info).takeUnretainedValue().continuation.yield()
      },
      &context, [folder] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), Self.latencySeconds,
      FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer))
    if events == nil { target.release() }
    return events
  }

  private final class Target: Sendable {
    let continuation: AsyncStream<Void>.Continuation

    init(_ continuation: AsyncStream<Void>.Continuation) {
      self.continuation = continuation
    }
  }
}
