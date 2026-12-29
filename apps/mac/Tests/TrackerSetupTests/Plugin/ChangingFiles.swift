import Foundation
import Synchronization
import Testing
import TrackerSetup

struct StopError: Error {}

/// The real files, with a record of every change and a way to act just before or after one. The volume can be faked. It
/// does not wait for the disk.
final class ChangingFiles: SetupFiles {
  enum Moment { case before, after }

  struct Change {
    /// Counted from 1.
    let number: Int
    let name: String
  }

  private let files = SystemSetupFiles()
  private let volumes: @Sendable (String) -> Int32?
  private let onChange: @Sendable (Change, Moment) throws -> Void
  private let recorded = Mutex<[String]>([])

  /// The changes begun so far, each with its path. A move has both of its paths.
  var changes: [String] { recorded.withLock { $0 } }

  init(
    volumes: @escaping @Sendable (String) -> Int32? = { _ in nil },
    onChange: @escaping @Sendable (Change, Moment) throws -> Void = { _, _ in }
  ) {
    self.volumes = volumes
    self.onChange = onChange
  }

  /// Stops at the change with this number, counted from 1: before it is made, or right after it.
  static func stopping(at number: Int, _ moment: Moment) -> ChangingFiles {
    ChangingFiles(onChange: { if ($0.number, $1) == (number, moment) { throw StopError() } })
  }

  func kind(of path: String) throws -> EntryKind? { try files.kind(of: path) }
  func resolve(_ path: String) -> String? { files.resolve(path) }
  func volume(of path: String) throws -> Int32 { try volumes(path) ?? files.volume(of: path) }
  func contents(of folder: String) throws -> [String] { try files.contents(of: folder) }
  func read(_ file: String) throws -> Data { try files.read(file) }

  func createFolder(_ path: String) throws { try change("create \(path)") { try files.createFolder(path) } }
  func createFile(_ path: String, _ content: Data) throws {
    try change("create \(path)") { try files.createFile(path, content) }
  }
  func move(_ path: String, to target: String) throws {
    try change("move \(path) to \(target)") { try files.move(path, to: target) }
  }
  func allowWriting(_ folder: String) throws { try change("allow \(folder)") { try files.allowWriting(folder) } }
  func writeThrough(_ path: String) throws { try change("sync \(path)") {} }
  func lock(_ file: String) throws -> FileLock? { try files.lock(file) }
  func remove(_ path: String) throws { try change("remove \(path)") { try files.remove(path) } }
  func removeFolderIfEmpty(_ path: String) throws {
    try change("remove \(path)") { try files.removeFolderIfEmpty(path) }
  }

  private func change(_ name: String, _ work: () throws -> Void) throws {
    let number = recorded.withLock { changes in
      changes.append(name)
      return changes.count
    }
    let change = Change(number: number, name: name)
    try onChange(change, .before)
    try work()
    try onChange(change, .after)
  }
}

/// Makes the attempt on a new bench for each change it makes, and stops it there. The last attempt runs to its end,
/// with at least `fewest` changes.
func stopAtEveryStep(
  _ moment: ChangingFiles.Moment, fewest: Int, _ attempt: (SetupBench, ChangingFiles) async throws -> Void
) async throws {
  var step = 1
  while true {
    let files = ChangingFiles.stopping(at: step, moment)
    try await attempt(SetupBench(), files)
    if files.changes.count < step { break }
    step += 1
    try #require(step < 100, "the operation never ends")
  }
  #expect(step > fewest, "the operation has fewer steps than it needs")
}

func stops(_ operation: () async throws -> Void) async -> Bool {
  do {
    try await operation()
    return false
  } catch is StopError {
    return true
  } catch {
    Issue.record(error)
    return false
  }
}

/// Where the operation kept a folder that is not ours.
func keptPath(_ operation: () async throws -> Void) async throws -> String {
  do {
    try await operation()
  } catch InstallError.foreignFolderKept(let path) {
    return path
  }
  throw CocoaError(.featureUnsupported)
}
