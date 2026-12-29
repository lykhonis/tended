import TrackerCore

/// Two clients with a folder each, a project and an ignored folder inside the first.
enum SampleRules {
  static let clientA = Target.client(clientID: "client-a", projectID: nil)
  static let clientB = Target.client(clientID: "client-b", projectID: nil)
  static let website = Target.client(clientID: "client-a", projectID: "website")

  static let rules = document(
    [
      client(
        "client-a", projects: [ConfigProject(id: "website", name: "Website", archived: false)],
        folders: [
          ConfigFolder(path: "/work/a", projectID: nil), ConfigFolder(path: "/work/a/site", projectID: "website"),
        ]
      ),
      client("client-b", folders: [ConfigFolder(path: "/work/b", projectID: nil)]),
    ], ignoredFolders: ["/work/a/play"])

  /// With one session of each client, seen before anything else happens.
  static func day() -> DayBuilder {
    var day = DayBuilder()
    day.config = ConfigHistory(versions: [version(1, rules, from: "2026-01-01")])
    day.seen("ses-a", folder: "/work/a", at: "08:00")
    day.seen("ses-b", folder: "/work/b", at: "08:00")
    return day
  }
}

extension DayBuilder {
  func decision(_ session: String, at moment: Moment, now: Moment = "01-31 00:00") -> TargetDecision {
    targets(now: now).decision(sessionID: session, at: moment.milliseconds)
  }

  func target(_ session: String, at moment: Moment, now: Moment = "01-31 00:00") -> Target {
    decision(session, at: moment, now: now).target
  }
}
