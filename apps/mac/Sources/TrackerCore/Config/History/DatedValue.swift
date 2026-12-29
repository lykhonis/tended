struct FromDay<Value> {
  let startDay: LocalDay
  let value: Value
}

extension FromDay: Sendable where Value: Sendable {}

/// One value over all days. This is the only place that decides which version's value applies on a day.
struct DatedValue<Value: Equatable & Sendable>: Sendable {
  private let defaultValue: Value
  /// The versions that changed the value, oldest version first.
  private let changes: [FromDay<Value>]

  /// `versions` holds the value in every version that counts, oldest version first.
  init(defaultValue: Value, versions: [FromDay<Value>]) {
    var changes: [FromDay<Value>] = []
    for version in versions where version.value != changes.last?.value ?? defaultValue {
      changes.append(version)
    }
    self.defaultValue = defaultValue
    self.changes = changes
  }

  init<Owner>(_ setting: ConfigSetting<Owner, Value>, in owners: [FromDay<Owner>]) where Value: ConfigText {
    self.init(
      defaultValue: setting.defaultValue,
      versions: owners.map { FromDay(startDay: $0.startDay, value: setting.value($0.value)) })
  }

  /// The highest version that has started decides, whatever the order of the start days.
  func value(on day: LocalDay) -> Value {
    changes.last { $0.startDay <= day }?.value ?? defaultValue
  }
}
