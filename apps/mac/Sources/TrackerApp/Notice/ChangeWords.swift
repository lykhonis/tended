import TrackerCore

struct ChangeWords: Equatable {
  let name: String
  let before: String
  let after: String

  init(_ change: ConfigChange) {
    let parts = Config.pathParts(change.path)
    let place = parts.first == "clients" ? parts.dropFirst() : parts[...]
    name = place.joined(separator: ", ")
    before = change.before ?? "none"
    after = change.after ?? "none"
  }

  private init(name: String, before: String, after: String) {
    (self.name, self.before, self.after) = (name, before, after)
  }

  var undone: ChangeWords { ChangeWords(name: name, before: after, after: before) }
  var sentence: String { "\(name): \(before) → \(after)" }
}
