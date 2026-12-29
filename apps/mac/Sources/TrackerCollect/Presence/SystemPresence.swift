import AppKit
import CoreGraphics
import Foundation
import TrackerCore
import notify

public struct TimeZoneWatchError: Error, Equatable {
  public let status: UInt32
}

/// The events of this Mac. None of them needs a permission. Lock, unlock, sleep, wake and clock changes arrive on
/// the main thread, so they need a running main run loop.
public struct SystemPresence: PresenceSystem {
  private let now: @Sendable () -> Int64
  private let workspace: NotificationCenter
  private let clock: NotificationCenter
  private let screenLocked: Notification.Name
  private let screenUnlocked: Notification.Name

  /// `now` gives milliseconds since 1970 in UTC.
  public init(now: @escaping @Sendable () -> Int64) {
    self.init(
      now: now, workspace: NSWorkspace.shared.notificationCenter, clock: .default,
      screenLocked: Notification.Name("com.apple.screenIsLocked"),
      screenUnlocked: Notification.Name("com.apple.screenIsUnlocked"))
  }

  init(
    now: @escaping @Sendable () -> Int64, workspace: NotificationCenter, clock: NotificationCenter,
    screenLocked: Notification.Name,
    screenUnlocked: Notification.Name
  ) {
    self.now = now
    self.workspace = workspace
    self.clock = clock
    self.screenLocked = screenLocked
    self.screenUnlocked = screenUnlocked
  }

  public func events() throws -> AsyncStream<PresenceEvent> {
    let (events, continuation) = AsyncStream.makeStream(of: PresenceEvent.self)
    let report: @Sendable (PresenceSignal) -> Void = { [now] signal in
      continuation.yield(PresenceEvent(signal: signal, at: now()))
    }

    let timeZoneToken = try watchTimeZone { report(.timeZoneChanged(identifier: timeZone())) }
    let sleep = NotificationObserver { report(.systemSlept) }
    let wake = NotificationObserver { report(.systemWoke) }
    let lock = NotificationObserver { report(.screenLocked) }
    let unlock = NotificationObserver { report(.screenUnlocked) }
    sleep.observe(NSWorkspace.willSleepNotification, in: workspace)
    wake.observe(NSWorkspace.didWakeNotification, in: workspace)
    lock.observeOtherProcesses(screenLocked)
    unlock.observeOtherProcesses(screenUnlocked)
    let timer = BoundaryTimer(every: ClockMinute.milliseconds, now: now) { [now] in
      // Read in this order, a sleep between two of the calls makes the input look older than the wake, never newer.
      let at = now()
      let sinceInput = Self.secondsSinceInput()
      let sinceWake = Self.secondsSinceWake()
      let signal = PresenceSignal.minuteEnded(secondsSinceInput: sinceInput, secondsSinceWake: sinceWake)
      continuation.yield(PresenceEvent(signal: signal, at: at))
    }
    let clockChange = NotificationObserver { timer.set() }
    clockChange.observe(.NSSystemClockDidChange, in: clock)

    continuation.onTermination = { [workspace, clock] _ in
      timer.cancel()
      notify_cancel(timeZoneToken)
      clock.removeObserver(clockChange)
      for observer in [sleep, wake] { workspace.removeObserver(observer) }
      for observer in [lock, unlock] { DistributedNotificationCenter.default().removeObserver(observer) }
    }
    return events
  }

  public func timeZone() -> String {
    // The process keeps the time zone it read first.
    NSTimeZone.resetSystemTimeZone()
    return TimeZone.current.identifier
  }

  static func secondsSinceInput() -> Double {
    // `kCGAnyInputEventType`, which Swift does not import. An imported C enumeration takes every raw value.
    let anyInput = CGEventType(rawValue: ~0)!
    return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
  }

  /// The kernel notes every wake, also one the owner did not cause and that sends no notification, on the clock that
  /// stops while the computer sleeps. Before the first sleep the value is 0, the start of that clock.
  static func secondsSinceWake() -> Result<Double, POSIXError> {
    var wokeAt: UInt64 = 0
    var size = MemoryLayout<UInt64>.size
    guard sysctlbyname("kern.wake_abs_time", &wokeAt, &size, nil, 0) == 0 else {
      return .failure(POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO))
    }
    var timebase = mach_timebase_info_data_t()
    mach_timebase_info(&timebase)
    let ticks = Double(mach_absolute_time()) - Double(wokeAt)
    return .success(ticks * Double(timebase.numer) / Double(timebase.denom) / 1_000_000_000)
  }

  private func watchTimeZone(_ onChange: @escaping @Sendable () -> Void) throws -> Int32 {
    var token: Int32 = 0
    let status = notify_register_dispatch(
      kNotifyTimeZoneChange, &token, DispatchQueue(label: "time-zone-watch"), { _ in onChange() })
    guard status == NOTIFY_STATUS_OK else { throw TimeZoneWatchError(status: status) }
    return token
  }
}

private final class NotificationObserver: NSObject, Sendable {
  private let onNotification: @Sendable () -> Void

  init(_ onNotification: @escaping @Sendable () -> Void) {
    self.onNotification = onNotification
  }

  func observe(_ name: Notification.Name, in center: NotificationCenter) {
    center.addObserver(self, selector: #selector(received), name: name, object: nil)
  }

  /// Without `deliverImmediately`, the system holds notifications of other processes back while the app is inactive.
  func observeOtherProcesses(_ name: Notification.Name) {
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(received), name: name, object: nil, suspensionBehavior: .deliverImmediately)
  }

  @objc private func received(_ notification: Notification) { onNotification() }
}
