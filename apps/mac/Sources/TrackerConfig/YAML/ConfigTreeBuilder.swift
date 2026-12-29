import TrackerCore

/// Builds the tree that the rules read, and refuses what the tree cannot show or what would make it large. It works on
/// one event at a time and without recursion, so a limit ends the reading where it is passed.
struct ConfigTreeBuilder {
  static let noTags = "Tags are not allowed. The type of a value comes from its key."

  private static let mostLevels = 8
  private static let mostValues = 20_000
  /// To compare two texts, Swift sorts each run of combining marks in a time that grows with the square of its length.
  private static let longestKey = 1_024

  /// A list or a map whose end has not come yet.
  private struct Open {
    let isMap: Bool
    let mark: SourceMark
    var items: [ConfigTree] = []
    var entries: [ConfigTreeEntry] = []
    /// The keys so far, each with its last place.
    var keys: [String: SourceMark] = [:]
    /// The key whose value comes next.
    var key: (name: String, mark: SourceMark)?

    var awaitsKey: Bool { isMap && key == nil }

    var tree: ConfigTree { isMap ? .map(entries, mark) : .list(items, mark) }

    mutating func add(_ value: ConfigTree) {
      if let key {
        entries.append(ConfigTreeEntry(key: key.name, keyMark: key.mark, value: value))
        self.key = nil
      } else {
        items.append(value)
      }
    }
  }

  private var open: [Open] = []
  private var root: ConfigTree?
  private var hasDocument = false
  private var valueCount = 0
  private var issues: [FoundIssue] = []

  static func tree(of text: SourceText) -> Result<ConfigTree, Refusal> {
    let events = YAMLEventReader(text)
    var builder = ConfigTreeBuilder()
    while true {
      switch events.next() {
      case .failure(let refusal):
        return .failure(Refusal(builder.issues + refusal.issues))
      case .success(let event):
        if case .streamEnd = event.content { return builder.result }
        if let last = builder.take(event) { return .failure(Refusal(builder.issues + [last])) }
      }
    }
  }

  private var result: Result<ConfigTree, Refusal> {
    guard issues.isEmpty else { return .failure(Refusal(issues)) }
    guard let root else {
      let start = SourceMark(line: 1, column: 1)
      return .failure(Refusal(.notOneDocument, start, "The file must hold one YAML document. It has none."))
    }
    return .success(root)
  }

  /// Gives the issue after which the file cannot be read on.
  private mutating func take(_ event: YAMLEvent) -> FoundIssue? {
    switch event.content {
    case .documentStart(let namesTags):
      if hasDocument {
        return issue(.notOneDocument, event, "The file must hold one YAML document. Another one begins here.")
      }
      hasDocument = true
      return namesTags ? issue(.tagNotAllowed, event, Self.noTags) : nil
    case .collectionEnd:
      if let closed = open.popLast() { add(closed.tree) }
      return nil
    case .scalar, .alias, .listStart, .mapStart:
      return open.last?.awaitsKey == true ? takeKey(event) : takeValue(event)
    case .streamEnd:
      return nil
    }
  }

  private mutating func takeKey(_ event: YAMLEvent) -> FoundIssue? {
    switch event.content {
    case .scalar(let name, _):
      open[open.count - 1].key = (name, event.mark)
      reportAnchorAndTag(event)
      guard name.utf8.count <= Self.longestKey else {
        return issue(.tooLarge, event, "A key can have at most \(Self.longestKey) bytes.")
      }
      if let earlier = open[open.count - 1].keys.updateValue(event.mark, forKey: name) {
        report(.duplicateKey, event, "This key is already in this map, in line \(earlier.line).")
      }
      return nil
    case .alias(let name):
      open[open.count - 1].key = ("*" + name, event.mark)
      report(.aliasNotAllowed, event, Self.noAliases)
      return nil
    case .listStart, .mapStart, .documentStart, .collectionEnd, .streamEnd:
      return issue(.syntax, event, "A key must be text, not a list or a map.")
    }
  }

  private mutating func takeValue(_ event: YAMLEvent) -> FoundIssue? {
    valueCount += 1
    guard valueCount <= Self.mostValues else {
      return issue(.tooLarge, event, "The file has more than \(Self.mostValues) values.")
    }
    reportAnchorAndTag(event)
    switch event.content {
    case .scalar(let characters, let quoted):
      add(.scalar(characters, quoted: quoted, event.mark))
    case .alias:
      report(.aliasNotAllowed, event, Self.noAliases)
      add(.scalar("", quoted: false, event.mark))
    case .listStart:
      return openLevel(isMap: false, event)
    case .mapStart:
      return openLevel(isMap: true, event)
    case .documentStart, .collectionEnd, .streamEnd:
      break
    }
    return nil
  }

  private mutating func openLevel(isMap: Bool, _ event: YAMLEvent) -> FoundIssue? {
    guard open.count < Self.mostLevels else {
      return issue(.tooDeep, event, "At most \(Self.mostLevels) levels of lists and maps are allowed.")
    }
    open.append(Open(isMap: isMap, mark: event.mark))
    return nil
  }

  private mutating func add(_ value: ConfigTree) {
    if open.isEmpty { root = value } else { open[open.count - 1].add(value) }
  }

  private mutating func reportAnchorAndTag(_ event: YAMLEvent) {
    if event.hasAnchor { report(.aliasNotAllowed, event, Self.noAliases) }
    if event.hasTag { report(.tagNotAllowed, event, Self.noTags) }
  }

  private mutating func report(_ code: ConfigIssueCode, _ event: YAMLEvent, _ detail: String) {
    issues.append(issue(code, event, detail))
  }

  private func issue(_ code: ConfigIssueCode, _ event: YAMLEvent, _ detail: String) -> FoundIssue {
    let place = open.compactMap { $0.isMap ? $0.key?.name : String($0.items.count) }
    return FoundIssue(code: code, place: place, mark: event.mark, detail: detail)
  }

  private static let noAliases = "Anchors and aliases are not allowed. Write the value out in both places."
}
