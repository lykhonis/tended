/// What a value in the configuration file may be, with its range.
indirect enum ConfigType: Sendable, Equatable {
  case integer(ClosedRange<Int>)
  case boolean
  case choice([String])
  /// Digits with up to this many decimals.
  case amount(maximumDecimals: Int)
  /// A code that `Money.fractionDigits` knows.
  case currency
  /// Lengths count Unicode scalars, as JSON Schema does.
  case text(length: ClosedRange<Int>, pattern: String)
  /// Text without `RefusedCharacters`.
  case line(length: ClosedRange<Int>)
  /// An absolute path with no `.` or `..` part, no trailing slash and no `RefusedCharacters`.
  case path(maximumLength: Int)
  case list(ConfigType)
  case map([ConfigKey])
}

/// One key of the configuration file.
struct ConfigKey: Sendable, Equatable {
  let name: String
  let type: ConfigType
  let isRequired: Bool
  /// The default as the file would write it; nil when leaving the key out means that there is no value here.
  let defaultText: String?
  /// Whether a change of the value applies from a day. Without it, the latest version applies to every day.
  let carriesDay: Bool

  init(_ name: String, _ type: ConfigType, isRequired: Bool = false, defaultText: String? = nil, carriesDay: Bool) {
    self.name = name
    self.type = type
    self.isRequired = isRequired
    self.defaultText = defaultText
    self.carriesDay = carriesDay
  }
}
