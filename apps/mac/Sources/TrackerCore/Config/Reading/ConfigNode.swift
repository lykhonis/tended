/// A value of the file with the type its field has and its place.
struct ConfigNode {
  let value: ConfigTree
  let type: ConfigType
  let place: [String]

  var mark: SourceMark? { value.mark }
}

/// A map of the file, with the values of the keys it may have.
struct ConfigNodeMap {
  let node: ConfigNode
  private let children: [String: ConfigNode]

  init(node: ConfigNode, children: [String: ConfigNode]) {
    self.node = node
    self.children = children
  }

  func child(_ key: ConfigKey) -> ConfigNode? {
    children[key.name]
  }

  func place(of key: ConfigKey) -> [String] {
    node.place + [key.name]
  }

  /// The items of a list. Each is named by its value, or by its value for `name` when it is a map, as `Config.changes`
  /// names them, and by its number while it has no valid name.
  func items(_ key: ConfigKey, namedBy name: ConfigKey? = nil) -> [ConfigNode] {
    guard let list = child(key), case .list(let values, _) = list.value, case .list(let type) = list.type else {
      return []
    }
    return values.enumerated().map { index, value in
      let part = Self.name(of: value, type: type, namedBy: name) ?? String(index)
      return ConfigNode(value: value, type: type, place: list.place + [part])
    }
  }

  private static func name(of value: ConfigTree, type: ConfigType, namedBy name: ConfigKey?) -> String? {
    switch value {
    case .map(let entries, _):
      guard let name, let entry = entries.first(where: { $0.has(name) }) else { return nil }
      return Self.name(of: entry.value, type: name.type, namedBy: nil)
    case .scalar(let text, _, _):
      return type.problem(with: value) == nil ? text : nil
    case .list:
      return nil
    }
  }
}
