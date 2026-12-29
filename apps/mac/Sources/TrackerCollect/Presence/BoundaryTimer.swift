import Foundation

/// Calls back at each multiple of an interval on the wall clock, and once after a wake when it missed any. It waits for
/// a time on that clock, so it must be set again when the clock is changed.
struct BoundaryTimer: Sendable {
  private let timer: any DispatchSourceTimer & Sendable
  private let interval: Int64
  private let now: @Sendable () -> Int64

  /// `interval` is in milliseconds, and `now` gives milliseconds since 1970 in UTC.
  init(every interval: Int64, now: @escaping @Sendable () -> Int64, onBoundary: @escaping @Sendable () -> Void) {
    // Without `strict` the system may delay the timer of an app in the background past the tolerance of a sample.
    timer = DispatchSource.makeTimerSource(flags: .strict, queue: DispatchQueue(label: "boundary-timer"))
    self.interval = interval
    self.now = now
    timer.setEventHandler(handler: onBoundary)
    set()
    timer.activate()
  }

  func set() {
    timer.schedule(
      wallDeadline: DispatchWallTime(timespec: Self.deadline(after: now(), every: interval)),
      repeating: .milliseconds(Int(interval)), leeway: .milliseconds(100))
  }

  static func boundary(after now: Int64, every interval: Int64) -> Int64 {
    now - now % interval + interval
  }

  static func deadline(after now: Int64, every interval: Int64) -> timespec {
    let next = boundary(after: now, every: interval)
    return timespec(tv_sec: Int(next / 1000), tv_nsec: Int(next % 1000) * 1_000_000)
  }

  func cancel() { timer.cancel() }
}
