import Foundation
import Synchronization
import System
import TrackerConfig
import TrackerCore

/// The configuration folder in memory. It reports every write, those of the service included, with the names it touched.
final class FakeDisk: Sendable {
  struct Write: Equatable {
    let file: ConfigFile
    let text: String
  }

  private struct State {
    var contents: [ConfigFile: ConfigFileContent] = [:]
    var writes: [Write] = []
    var reads = 0
    var failing: Set<ConfigFile> = []
    var isNameless = false
    var isSilent = false
    var hasUntoldChange = false
    var beforeReplacing: (@Sendable () -> Void)?
    var folderError: ConfigFolderError?
  }

  let feed = ChangeFeed()
  /// Is told of every save of somebody else and every write of the service, before anything can follow from it.
  let onChange: @Sendable (Journal.Event) -> Void
  private let state = Mutex(State())

  init(onChange: @escaping @Sendable (Journal.Event) -> Void = { _ in }) { self.onChange = onChange }

  /// What the service has written, in order.
  var writes: [Write] { state.withLock { $0.writes } }
  /// How often the service has read `config.yaml` to decide. The last read before a rename is not among them.
  var reads: Int { state.withLock { $0.reads } }

  func content(_ file: ConfigFile) -> ConfigFileContent { state.withLock { $0.contents[file] ?? .missing } }

  func text(_ file: ConfigFile = .config) -> String? {
    content(file).text
  }

  func configWrites() -> [String] { writes.filter { $0.file == .config }.map(\.text) }

  func forgetWrites() {
    state.withLock {
      $0.writes = []
      $0.reads = 0
    }
  }

  func fail(_ files: Set<ConfigFile>) { state.withLock { $0.failing = files } }
  func refuseFolder(_ error: ConfigFolderError?) { state.withLock { $0.folderError = error } }
  /// While true, nobody is told of any change.
  func keepSilent(_ isSilent: Bool) { state.withLock { $0.isSilent = isSilent } }
  /// Whether somebody saved the file last and nobody was told.
  var hasUntoldChange: Bool {
    get { state.withLock { $0.hasUntoldChange } }
    set { state.withLock { $0.hasUntoldChange = newValue } }
  }
  func reportWithoutNames() { state.withLock { $0.isNameless = true } }

  /// Runs once, after the first read of the service and before the rename of its next write of `config.yaml`.
  func beforeReplacing(_ work: @escaping @Sendable () -> Void) { state.withLock { $0.beforeReplacing = work } }

  /// Somebody else saves the file. nil deletes it.
  func save(_ text: String?) {
    put(text.map { .text(Data($0.utf8)) } ?? .missing)
  }

  func put(_ content: ConfigFileContent) {
    state.withLock {
      $0.contents[.config] = content
      $0.hasUntoldChange = $0.isSilent
      onChange(.saved(content.text))
    }
    report([ConfigFile.config.rawValue])
  }

  func report(_ names: Set<String>) {
    let (isSilent, isNameless) = state.withLock { ($0.isSilent, $0.isNameless) }
    if !isSilent { feed.add(isNameless ? [] : names) }
  }

  func connection(_ power: Power) -> any ConfigFiles { Connection(disk: self, power: power) }

  private struct Connection: ConfigFiles {
    let disk: FakeDisk
    let power: Power
    let paths = ConfigPaths(
      config: "/example/config.yaml", schema: "/example/config.schema.json", status: "/example/status.yaml",
      guide: "/example/README.md")

    func prepareFolder() throws {
      if let error = disk.state.withLock({ $0.folderError }) { throw error }
    }

    func read(_ file: ConfigFile) -> ConfigFileContent {
      guard power.isOn else { return .unreadable(.system(.ioError)) }
      return disk.state.withLock { state in
        let content = state.contents[file] ?? .missing
        if file == .config {
          state.reads += 1
          disk.onChange(.read(content.text))
        }
        return content
      }
    }

    func replace(_ file: ConfigFile, with content: Data, ifStill expected: ConfigFileContent?) throws -> Bool {
      let temporary = ".\(file.rawValue).temporary"
      return try power.run("write \(file.rawValue)") {
        if file == .config {
          let work = disk.state.withLock { state in
            defer { state.beforeReplacing = nil }
            return state.beforeReplacing
          }
          work?()
        }
        let isWritten = try disk.state.withLock { state in
          guard !state.failing.contains(file) else { throw Errno.noSpace }
          guard expected == nil || state.contents[file] ?? .missing == expected else { return false }
          if file == .config {
            disk.onChange(.wrote(String(decoding: content, as: UTF8.self), over: state.contents[file]?.text))
          }
          state.contents[file] = .text(content)
          state.writes.append(Write(file: file, text: String(decoding: content, as: UTF8.self)))
          return true
        }
        disk.report(isWritten ? [temporary, file.rawValue] : [temporary])
        return isWritten
      }
    }

    func changes() throws -> AsyncStream<Set<String>> {
      disk.feed.open()
    }
  }
}

extension ConfigFileContent {
  /// Of a file that cannot be read, a name that no text has.
  fileprivate var text: String? {
    switch self {
    case .missing: nil
    case .text(let data, _): String(decoding: data, as: UTF8.self)
    case .unreadable(let reason, let identity): "unreadable: \(reason) \(identity?.size ?? 0)"
    }
  }
}
