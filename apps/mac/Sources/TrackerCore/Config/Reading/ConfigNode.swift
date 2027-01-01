/// A value of the file with the type its field has and its place.
struct ConfigNode {
  let value: ConfigTree
  let type: ConfigType
  let place: [String]

  var mark: SourceMark? { value.mark }
}

enum ConfigItemName {
  case value
  case valueOf(ConfigKey)
  case site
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

  /// The items of a list, each named as `Config.changes` names it, and by its number while it has no valid name.
  func items(_ key: ConfigKey, namedBy name: ConfigItemName = .value) -> [ConfigNode] {
    guard let list = child(key), case .list(let values, _) = list.value, case .list(let type) = list.type else {
      return []
    }
    return values.enumerated().map { index, value in
      let part = Self.name(of: value, type: type, namedBy: name) ?? String(index)
      return ConfigNode(value: value, type: type, place: list.place + [part])
    }
  }

  private static func name(of value: ConfigTree, type: ConfigType, namedBy name: ConfigItemName) -> String? {
    switch name {
    case .value: text(of: value, type: type)
    case .valueOf(let key): text(of: key, in: value)
    case .site: site(value)?.text
    }
  }

  private static func site(_ value: ConfigTree) -> SitePattern? {
    guard let host = text(of: ConfigFields.Site.host.key, in: value) else { return nil }
    return SitePattern(
      host: host, port: text(of: ConfigFields.Site.port.field.key, in: value).flatMap { Int($0) },
      path: text(of: ConfigFields.Site.path.field.key, in: value))
  }

  private static func text(of key: ConfigKey, in value: ConfigTree) -> String? {
    guard case .map(let entries, _) = value else { return nil }
    return entries.first { $0.has(key) }.flatMap { text(of: $0.value, type: key.type) }
  }

  private static func text(of value: ConfigTree, type: ConfigType) -> String? {
    guard case .scalar(let text, _, _) = value, type.problem(with: value) == nil else { return nil }
    return text
  }
}
