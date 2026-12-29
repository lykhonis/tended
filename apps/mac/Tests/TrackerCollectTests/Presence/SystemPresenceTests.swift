import AppKit
import Foundation
import Synchronization
import Testing

@testable import TrackerCollect

/// Notifications come from centers of the test's own or carry invented names, so no other process takes them for a
/// real lock or sleep.
@Suite struct SystemPresenceTests {
  private let workspace = NotificationCenter()
  private let clockCenter = NotificationCenter()
  private let locked = Notification.Name("tracker-test.locked.\(UUID().uuidString)")
  private let unlocked = Notification.Name("tracker-test.unlocked.\(UUID().uuidString)")

  @Test(.timeLimit(.minutes(5))) func sleepAndWakeAreReportedWithTheirTime() async throws {
    let slept = wallClock()
    let clock = Mutex(slept)
    var events = try changes(of: system(now: { clock.withLock { $0 } }))
    workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
    clock.withLock { $0 += 1 }
    workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
    #expect(await events.next() == PresenceEvent(signal: .systemSlept, at: slept))
    #expect(await events.next() == PresenceEvent(signal: .systemWoke, at: slept + 1))
  }

  @Test(.timeLimit(.minutes(5))) func lockAndUnlockAreReportedWhileTheAppIsInactive() async throws {
    let center = DistributedNotificationCenter.default()
    var events = try changes(of: system())
    // What the system does to an app that is not the active one.
    center.suspended = true
    defer { center.suspended = false }
    center.postNotificationName(locked, object: nil)
    center.postNotificationName(unlocked, object: nil)
    #expect(await events.next()?.signal == .screenLocked)
    #expect(await events.next()?.signal == .screenUnlocked)
  }

  @Test func aBoundaryIsTheNextMultipleOfTheInterval() {
    #expect(BoundaryTimer.boundary(after: time("10:00:45"), every: 60_000) == time("10:01:00"))
    #expect(BoundaryTimer.boundary(after: time("10:01:00"), every: 60_000) == time("10:02:00"))
    #expect(BoundaryTimer.boundary(after: time("10:01:00") - 1, every: 60_000) == time("10:01:00"))
  }

  @Test func theTimerIsSetToTheNextBoundary() {
    let deadline = BoundaryTimer.deadline(after: 1_772_445_645_250, every: 500)
    #expect(deadline.tv_sec == 1_772_445_645)
    #expect(deadline.tv_nsec == 500_000_000)
  }

  @Test(.timeLimit(.minutes(5))) func theTimerRepeats() async throws {
    let (ticks, continuation) = AsyncStream.makeStream(of: Void.self)
    let timer = BoundaryTimer(every: 50, now: wallClock) { continuation.yield() }
    defer { timer.cancel() }
    var iterator = ticks.makeAsyncIterator()
    for _ in 1...3 { try #require(await iterator.next() != nil) }
  }

  @Test(.timeLimit(.minutes(5))) func aClockSetBackSetsTheTimerAgain() async throws {
    let clock = Mutex(wallClock() + 3_600_000)
    var events = try system(now: { clock.withLock { $0 } }).events().makeAsyncIterator()
    // The timer now waits for an hour. The next boundary of the new time is in the past, so it is due at once.
    let setBack = wallClock() - 3_600_000
    clock.withLock { $0 = setBack }
    clockCenter.post(name: .NSSystemClockDidChange, object: nil)
    #expect(await events.next()?.at == setBack)
  }

  @Test func theTimeSinceTheLastInputIsATime() {
    let seconds = SystemPresence.secondsSinceInput()
    #expect(seconds.isFinite && seconds >= 0)
  }

  @Test func theTimeSinceTheLastWakeIsWithinTheTimeAwakeSinceTheStart() throws {
    let seconds = try SystemPresence.secondsSinceWake().get()
    #expect(seconds > 0 && seconds <= ProcessInfo.processInfo.systemUptime)
  }

  @Test func theTimeZoneIsAKnownOne() {
    #expect(TimeZone(identifier: system().timeZone()) != nil)
  }

  /// Without the ends of real minutes, which can come at any time.
  private func changes(
    of system: SystemPresence
  ) throws -> AsyncFilterSequence<AsyncStream<PresenceEvent>>.AsyncIterator {
    try system.events().filter { event in
      if case .minuteEnded = event.signal { false } else { true }
    }.makeAsyncIterator()
  }

  private func system(now: @escaping @Sendable () -> Int64 = wallClock) -> SystemPresence {
    SystemPresence(
      now: now, workspace: workspace, clock: clockCenter, screenLocked: locked, screenUnlocked: unlocked)
  }
}

private let wallClock: @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }
