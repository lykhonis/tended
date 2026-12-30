/// What the monitor does with the system and the store. Each can fail while the others work.
public enum PresenceWork: Sendable, CaseIterable {
  /// Storing what was observed.
  case storage
  /// Storing when the app was running.
  case runningTime
  /// Reading whether tracking is paused.
  case pauses
  /// Asking the system when the computer woke.
  case wakeTime
}
