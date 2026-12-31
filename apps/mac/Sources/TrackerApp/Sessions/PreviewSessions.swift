#if DEBUG
  import Foundation
  import TrackerCore

  struct PreviewSessions {
    private(set) var observations: [Observation] = []
    // The real time, because the previews count seconds from it.
    static let now = Int64(Date.now.timeIntervalSince1970 * 1000)
    static let timeInAZoneWhereItIsAsLateAsInTheDayWithAGap = {
      let ahead = Int(PreviewDay.gap.now * 3600) - Int(now / 1000 % 86_400)
      return LocalTime(timeZone: TimeZone(secondsFromGMT: ahead > 43_200 ? ahead - 86_400 : ahead) ?? .gmt)
    }()

    private mutating func add(_ data: ObservationData, _ session: String, minutesAgo: Double) {
      observations.append(
        Observation(
          id: "\(session)-\(observations.count)", source: .server,
          at: Self.now - Int64(minutesAgo * Double(ClockMinute.milliseconds)),
          sessionID: session, data: data))
    }

    mutating func session(
      _ id: String, _ title: String?, in folder: String, parent: String? = nil, from minutesAgo: Double
    ) {
      add(
        .sessionSeen(SessionFacts(directory: "/Users/sample/work/\(folder)", parentID: parent, title: title)), id,
        minutesAgo: minutesAgo)
    }

    mutating func run(
      _ id: String, from start: Double, to end: Double? = nil, _ outcome: RunOutcome = .succeeded, prompt: Bool = true
    ) {
      if prompt { add(.promptSent(messageID: "\(id)-\(start)", automation: false), id, minutesAgo: start) }
      add(.runStarted, id, minutesAgo: start - 0.01)
      if let end {
        add(.runEnded(outcome: outcome), id, minutesAgo: end)
      } else {
        for ago in stride(from: start - 1, through: 0, by: -1) { add(.runAlive, id, minutesAgo: ago) }
      }
    }

    mutating func ask(_ id: String, _ type: OwnerRequestType, at asked: Double, answered: Double? = nil) {
      add(.ownerAsked(requestID: "\(id)-\(asked)", type: type), id, minutesAgo: asked)
      if let answered { add(.ownerAnswered(requestID: "\(id)-\(asked)", type: type), id, minutesAgo: answered) }
    }

    static let none = PreviewSessions()

    static var one: PreviewSessions {
      var day = PreviewSessions()
      day.session("rounding", "Fix rounding in the checkout total", in: "acme-storefront", from: 4)
      day.run("rounding", from: 4)
      return day
    }

    static var done: PreviewSessions {
      var day = PreviewSessions()
      day.addOld()
      day.session("rounding", "Fix rounding in the checkout total", in: "acme-storefront", from: 190)
      day.run("rounding", from: 190, to: 158)
      day.run("rounding", from: 44, to: 12)
      day.session("dates", "Upgrade the date library", in: "harbor-api", from: 60)
      day.run("dates", from: 60, to: 26, .failed)
      return day
    }

    static var many: PreviewSessions {
      var day = PreviewSessions()
      day.addOld()
      day.session("columns", "Rename the export columns", in: "harbor-api", from: 100)
      day.run("columns", from: 100, to: 85)
      day.run("columns", from: 14)
      day.ask("columns", .permission, at: 3)
      day.session("rounding", "Fix rounding in the checkout total", in: "acme-storefront", from: 310)
      day.run("rounding", from: 310, to: 262)
      day.run("rounding", from: 24)
      day.ask("rounding", .form, at: 20, answered: 18)
      day.session("callers", "Find every caller of the old total", in: "acme-storefront", parent: "rounding", from: 11)
      day.run("callers", from: 11, to: 7, prompt: false)
      day.session("currencies", "Check currencies without cents", in: "acme-storefront", parent: "rounding", from: 6)
      day.run("currencies", from: 6, prompt: false)
      day.session(
        "guide", "Rewrite the onboarding guide so that it covers teams, roles and the new import, step by step",
        in: "atlas-documentation-website-and-help-center", from: 130)
      day.run("guide", from: 130, to: 96)
      day.run("guide", from: 52)
      day.session("dates", "Upgrade the date library", in: "harbor-api", from: 45)
      day.run("dates", from: 45, to: 5)
      day.session("upload", "Find the flaky upload test", in: "harbor-api", from: 160)
      day.run("upload", from: 160, to: 131, .failed)
      return day
    }

    static func firstOfMany(_ count: Int) -> PreviewSessions {
      let all = LiveSession.all(observations: many.observations, eventLimit: 0, now: now)
      let shown = Set(all.prefix(count).flatMap { [$0.id] + $0.subagents.map(\.id) })
      var day = PreviewSessions()
      day.observations = many.observations.filter { $0.sessionID.map(shown.contains) ?? false }
      return day
    }

    private mutating func addOld() {
      session("icons", nil, in: "field-notes", from: 420)
      run("icons", from: 420, to: 401)
      session("search", "Make search ignore accents", in: "field-notes", from: 380)
      run("search", from: 380, to: 330)
      run("search", from: 240, to: 215, .interrupted)
      session("invoice", "Print the invoice number on every page", in: "acme-storefront", from: 350)
      run("invoice", from: 350, to: 342)
    }
  }

  extension SessionsModel {
    static func preview(_ day: PreviewSessions) -> SessionsModel {
      SessionsModel(
        store: PreviewStore(sessions: day.observations), activity: RecordingActivity(), now: { PreviewSessions.now },
        time: PreviewSessions.timeInAZoneWhereItIsAsLateAsInTheDayWithAGap)
    }
  }
#endif
