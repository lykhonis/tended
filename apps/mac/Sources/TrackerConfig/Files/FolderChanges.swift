import CoreServices
import Foundation

/// The names that the system's file events give for a folder.
struct FolderChanges {
  private static let latencySeconds: CFTimeInterval = 0.2

  let folder: String

  /// The folder must be there. It can go and come back later.
  func names() throws -> AsyncStream<Set<String>> {
    guard let resolved = realpath(folder, nil) else { throw ConfigFolderError.notWatched(path: folder) }
    defer { free(resolved) }
    // Every change counts, because each has other names.
    let (names, continuation) = AsyncStream.makeStream(of: Set<String>.self)
    let target = Target(folder: String(cString: resolved), continuation: continuation)
    guard let events = createStream(target) else { throw ConfigFolderError.notWatched(path: folder) }
    FSEventStreamSetDispatchQueue(events, DispatchQueue(label: "config-folder"))
    guard FSEventStreamStart(events) else {
      FSEventStreamInvalidate(events)
      FSEventStreamRelease(events)
      throw ConfigFolderError.notWatched(path: folder)
    }
    // Only this closure uses the stream from here on, and it runs once.
    nonisolated(unsafe) let running = events
    continuation.onTermination = { _ in
      FSEventStreamStop(running)
      FSEventStreamInvalidate(running)
      FSEventStreamRelease(running)
    }
    return names
  }

  private func createStream(_ target: Target) -> FSEventStreamRef? {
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
        Unmanaged<Target>.fromOpaque(info).takeUnretainedValue().report(
          (0..<count).map { (String(cString: paths[$0]), flags[$0]) })
      },
      &context, [target.folder] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), Self.latencySeconds,
      FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer))
    if events == nil { retained.release() }
    return events
  }

  private final class Target: Sendable {
    /// Without symbolic links, as the events name it.
    let folder: String
    private let continuation: AsyncStream<Set<String>>.Continuation

    init(folder: String, continuation: AsyncStream<Set<String>>.Continuation) {
      self.folder = folder
      self.continuation = continuation
    }

    func report(_ events: [(path: String, flags: FSEventStreamEventFlags)]) {
      let names = events.map { name(of: $0.path, $0.flags) }
      let touched = Set(names.compactMap(\.self))
      if !touched.isEmpty { continuation.yield(touched) }
      if names.contains(nil) { continuation.yield([]) }
    }

    /// nil when the event is about the folder as a whole, or when the system has lost what it was about.
    private func name(of path: String, _ flags: FSEventStreamEventFlags) -> String? {
      guard flags & FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs) == 0,
        path.hasPrefix("\(folder)/")
      else { return nil }
      return String(path.dropFirst(folder.count + 1))
    }
  }
}
