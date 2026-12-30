import TrackerCore
import Yams

extension YAMLConfigCodec {
  /// Writes block style. `firstLine` is the whole first line, a comment with its `#`.
  public static func write(_ tree: ConfigTree, firstLine: String) -> String {
    do {
      return firstLine + "\n" + (try Yams.serialize(node: Node(tree), width: -1, allowUnicode: true))
    } catch {
      // Yams fails only without memory or for a node that names an anchor or a tag, and `Node(tree)` names none.
      preconditionFailure("A configuration could not be written as YAML: \(error)")
    }
  }
}

extension Node {
  fileprivate init(_ tree: ConfigTree) {
    switch tree {
    case .scalar(let text, let quoted, _):
      self = Node(text, .implicit, quoted ? .doubleQuoted : .plain)
    case .list(let items, _):
      self = Node(items.map { Node($0) }, .implicit, .block)
    case .map(let entries, _):
      self = Node(entries.map { (Node($0.key, .implicit, .plain), Node($0.value)) }, .implicit, .block)
    }
  }
}
