import TrackerCore

struct AssignTarget: Hashable, Sendable {
  let clientID: String
  let projectID: String?
  let client: String
  let project: String?

  var name: String { ClientWords.name(client: client, project: project) }

  static func all(of client: ConfigClient) -> [AssignTarget] {
    guard !client.archived else { return [] }
    let whole = AssignTarget(clientID: client.id, projectID: nil, client: client.name, project: nil)
    return [whole]
      + client.projects.filter { !$0.archived }.map {
        AssignTarget(clientID: client.id, projectID: $0.id, client: client.name, project: $0.name)
      }
  }
}
