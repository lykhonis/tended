import Foundation
import Synchronization
import TrackerCore

@testable import TrackerConfig

/// A store, a folder and a clock on which services run one after another.
struct ServiceBench: Sendable {
  let store: MemoryStore
  let disk: FakeDisk
  let clock = TestClock()
  let failures = Failures()
  let zone = Zone()

  final class Failures: Sendable {
    private let reported = Mutex<[any Error]>([])
    var all: [any Error] { reported.withLock { $0 } }
    func add(_ error: any Error) { reported.withLock { $0.append(error) } }
  }

  /// Where the Mac is.
  final class Zone: Sendable {
    private let current = Mutex(TimeZone(identifier: "Pacific/Auckland") ?? .gmt)
    var value: TimeZone { current.withLock { $0 } }
    func move(to identifier: String) { current.withLock { $0 = TimeZone(identifier: identifier) ?? $0 } }
  }

  func service(_ power: Power = Power()) -> ConfigService {
    ConfigService(
      store: store.connection(power), files: disk.connection(power), productName: "Example",
      now: { [clock] in clock.now }, timeZone: { [zone] in zone.value },
      wait: { [clock] duration in
        guard power.isOn else { throw Stopped() }
        try await clock.wait(duration)
      },
      onFailure: { [failures] in failures.add($0) })
  }

  /// Every version with its text, all from an earlier day, the last ones undone, and the texts of the file and of the
  /// kept hash.
  init(
    _ versions: [(ConfigDocument, String)] = [], undone: Int = 0, file: String? = nil, kept: String? = nil,
    onChange: @escaping @Sendable (Journal.Event) -> Void = { _ in }
  ) throws {
    store = MemoryStore(onChange: onChange)
    disk = FakeDisk(onChange: onChange)
    let connection = store.connection(Power())
    for (document, text) in versions {
      _ = try connection.appendConfigVersion(
        source: text, document: document, origin: .file, acceptedAt: 0, acceptedDay: "2026-05-01", applyFrom: nil,
        fileSHA256: nil)
    }
    if undone > 0 {
      let last = Array((versions.count - undone + 1)...versions.count)
      _ = try connection.appendConfigUndo(versions: last, at: 0, unlessBlocked: { _ in [] })
    }
    if let kept { try connection.setConfigFileHash(sha(kept)) }
    disk.save(file)
    store.forgetWrites()
  }

  /// Returns when every change has been dealt with, and the look that followed it is over.
  func settle(_ service: ConfigService) async {
    while true {
      await disk.feed.taken()
      guard let following = await service.following else { return }
      await following.value
    }
  }

  func forgetWrites() {
    store.forgetWrites()
    disk.forgetWrites()
  }

  /// What a program reads in `status.yaml`: the value of a key at the top level.
  func status(_ key: String) throws -> ConfigTree? {
    guard case .map(let entries, _) = try tree(read(disk.text(.status) ?? "")) else { return nil }
    return entries.first { $0.key == key }?.value
  }

  func statusText(_ key: String) throws -> String? {
    guard case .scalar(let text, _, _) = try status(key) else { return nil }
    return text
  }

  func statusChanges(_ key: String) throws -> [ConfigChange] {
    guard case .list(let items, _) = try status(key) else { return [] }
    return items.map { item in
      guard case .map(let entries, _) = item else { return ConfigChange(path: "", before: nil, after: nil) }
      func text(_ key: String) -> String? {
        guard case .scalar(let text, let quoted, _) = entries.first(where: { $0.key == key })?.value else { return nil }
        return quoted ? text : nil
      }
      return ConfigChange(path: text("path") ?? "", before: text("before"), after: text("after"))
    }
  }
}
