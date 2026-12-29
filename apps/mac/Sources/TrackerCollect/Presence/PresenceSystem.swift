import Foundation

public enum PresenceSignal: Sendable, Equatable {
  /// A clock minute ended. Neither time counts what the computer slept. `secondsSinceWake` counts from the last wake of
  /// any kind, or from the start of the computer when it has not slept.
  case minuteEnded(secondsSinceInput: Double, secondsSinceWake: Result<Double, POSIXError>)
  case screenLocked
  case screenUnlocked
  case systemSlept
  case systemWoke
  case timeZoneChanged(identifier: String)
}

public struct PresenceEvent: Sendable, Equatable {
  public let signal: PresenceSignal
  /// When the system reported it, in milliseconds since 1970 in UTC.
  public let at: Int64

  public init(signal: PresenceSignal, at: Int64) {
    self.signal = signal
    self.at = at
  }
}

/// What the system tells about the owner's presence, as the monitor uses it.
public protocol PresenceSystem: Sendable {
  /// Gives every event in order, from the moment of the call until the stream is cancelled.
  func events() throws -> AsyncStream<PresenceEvent>

  /// The identifier of the current time zone.
  func timeZone() -> String
}
