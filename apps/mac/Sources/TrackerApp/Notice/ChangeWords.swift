import TrackerCore

enum ChangeWords {
  static func of(_ change: ConfigChange) -> String {
    let parts = Config.pathParts(change.path)
    let place = parts.first == "clients" ? parts.dropFirst() : parts[...]
    return "\(place.joined(separator: ", ")): \(change.before ?? "none") → \(change.after ?? "none")"
  }
}
