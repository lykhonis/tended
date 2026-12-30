import CoreServices
import Foundation

public struct FolderWatchError: Error, Equatable {
  public let folder: String
}

/// What the system tells of a folder at one moment.
public struct FolderEvent: Sendable, Equatable {
  /// The paths of the entries that changed, relative to the folder.
  public let names: Set<String>
  /// Whether something changed that has no name: the folder as a whole, or what the system has lost.
  public let hasUnnamed: Bool
}

/// The file-level events of a folder, which also tell of a line appended to an existing file. The folder can go and
/// come back while it is watched.
public struct FolderEvents: Sendable {
  private static let latencySeconds: CFTimeInterval = 0.2

  private let folder: String

  public init(folder: String) {
    self.folder = folder
  }

  /// Gives what `report` makes of each change, from the moment of the call until the stream is cancelled. A folder that
  /// is not there yet is watched too when no link leads to it.
  public func stream<Element: Sendable>(
    bufferingPolicy: AsyncStream<Element>.Continuation.BufferingPolicy = .unbounded,
    report: @escaping @Sendable (FolderEvent, AsyncStream<Element>.Continuation) -> Void
  ) throws(FolderWatchError) -> AsyncStream<Element> {
    let (stream, continuation) = AsyncStream.makeStream(of: Element.self, bufferingPolicy: bufferingPolicy)
    let target = Target(folder: resolved) { report($0, continuation) }
    guard let events = Self.createStream(target) else { throw FolderWatchError(folder: folder) }
    FSEventStreamSetDispatchQueue(events, DispatchQueue(label: "folder-events"))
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
    return stream
  }

  /// Without symbolic links, as the events name it.
  private var resolved: String {
    guard let path = realpath(folder, nil) else { return folder }
    defer { free(path) }
    return String(cString: path)
  }

  private static func createStream(_ target: Target) -> FSEventStreamRef? {
    let retained = Unmanaged.passRetained(target)
    // The stream takes over the retained target and releases it with itself.
    var context = FSEventStreamContext(
      version: 0, info: retained.toOpaque(), retain: nil,
      release: { info in
        guard let info else { return }
        Unmanaged<Target>.fromOpaque(info).release()
      }, copyDescription: nil)
    let events = FSEventStreamCreate(
      nil,
      { _, info, count, paths, flags, _ in
        guard let info else { return }
        let paths = paths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
        Unmanaged<Target>.fromOpaque(info).takeUnretainedValue().take(
          (0..<count).map { (String(cString: paths[$0]), flags[$0]) })
      },
      &context, [target.folder] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latencySeconds,
      FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer))
    if events == nil { retained.release() }
    return events
  }

  private final class Target: Sendable {
    let folder: String
    private let report: @Sendable (FolderEvent) -> Void

    init(folder: String, report: @escaping @Sendable (FolderEvent) -> Void) {
      self.folder = folder
      self.report = report
    }

    func take(_ events: [(path: String, flags: FSEventStreamEventFlags)]) {
      let names = events.map { name(of: $0.path, $0.flags) }
      report(FolderEvent(names: Set(names.compactMap(\.self)), hasUnnamed: names.contains(nil)))
    }

    private func name(of path: String, _ flags: FSEventStreamEventFlags) -> String? {
      guard flags & FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs) == 0,
        path.hasPrefix("\(folder)/")
      else { return nil }
      return String(path.dropFirst(folder.count + 1))
    }
  }
}
