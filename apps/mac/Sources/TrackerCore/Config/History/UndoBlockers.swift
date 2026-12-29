extension Config {
  /// The identifiers that undoing the version would take away and that `references` names: `client-a` for a client,
  /// `client-a/website` for a project of it. Empty: the undo is allowed.
  public static func undoBlockers(history: ConfigHistory, version: Int, references: ConfigReferences) -> [String] {
    let remaining = Dictionary(
      history.without(version: version).current.clients.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
    return history.current.clients.flatMap { client in
      let kept = Set(remaining[client.id]?.projects.map(\.id) ?? [])
      let named = references.projectIDs[client.id] ?? []
      let projects = client.projects.map(\.id).filter { !kept.contains($0) && named.contains($0) }
      let isTakenAway = remaining[client.id] == nil && references.clientIDs.contains(client.id)
      return (isTakenAway ? [client.id] : []) + projects.map { "\(client.id)/\($0)" }
    }
  }
}
