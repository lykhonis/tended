import Foundation
import Synchronization
import Testing
import TrackerCore
import TrackerStore

@Suite struct LockTests {
  private let file: TemporaryDatabase
  private let store: ObservationStore
  private let plain: PlainConnection

  init() throws {
    file = try TemporaryDatabase()
    store = ObservationStore(database: try file.open())
    plain = try PlainConnection(path: file.path)
  }

  @Test(arguments: ["BEGIN IMMEDIATE", "BEGIN EXCLUSIVE"])
  func aWriteWaitsForTheLockOfAnotherConnection(lock: String) throws {
    try plain.execute(lock)
    let began = DispatchSemaphore(value: 0)
    let stored = ThreadCall { [store] in
      began.signal()
      return try store.insert([Samples.run("a")], receivedAt: Samples.receivedAt)
    }
    #expect(began.wait(timeout: .now() + .seconds(10)) == .success)
    Thread.sleep(forTimeInterval: 0.1)
    try plain.execute("COMMIT")
    #expect(try stored.value() == 1)
    #expect(try store.observations(ObservationQuery()) == [Samples.run("a")])
  }

  @Test func aReadWaitsForTheLockOfAnotherConnection() throws {
    _ = try store.insert([Samples.run("a")], receivedAt: Samples.receivedAt)
    try plain.execute("BEGIN EXCLUSIVE")
    let began = DispatchSemaphore(value: 0)
    let read = ThreadCall { [store] in
      began.signal()
      return try store.observations(ObservationQuery())
    }
    #expect(began.wait(timeout: .now() + .seconds(10)) == .success)
    Thread.sleep(forTimeInterval: 0.1)
    try plain.execute("COMMIT")
    #expect(try read.value() == [Samples.run("a")])
  }
}

/// Runs a call on a thread of its own. Tests that calculate can take every thread of Swift's tasks, so a wait for a
/// lock must not run on one of them.
private final class ThreadCall<Value: Sendable>: Sendable {
  private let finished = DispatchSemaphore(value: 0)
  private let outcome = Mutex<Result<Value, any Error>>(.failure(CallHasNoOutcome()))

  init(_ call: @escaping @Sendable () throws -> Value) {
    Thread { [self] in
      outcome.withLock { $0 = Result { try call() } }
      finished.signal()
    }.start()
  }

  func value() throws -> Value {
    finished.wait()
    return try outcome.withLock { try $0.get() }
  }
}

/// The outcome before the call has finished. `value()` only reads it after the call has finished.
private struct CallHasNoOutcome: Error {}
