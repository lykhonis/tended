#if DEBUG
  import SwiftUI
  import TrackerCore

  struct DaySample: CalculationLoading {
    static let now: Int64 = 1_768_500_000_000
    private static let start: Int64 = 1_768_435_200_000
    static let half = TimeRange(start: at(14, 30), end: at(15, 15))

    var hasClients = true

    var changes: AsyncStream<Void> { AsyncStream { _ in } }

    func calculationInput(range: TimeRange, now: Int64, config: ConfigHistory?) throws -> CalculationInput {
      CalculationInput(
        observations: Self.observations, imports: [],
        appRuns: [AppRun(startedAt: Self.at(8, 0), lastAliveAt: Self.now, stoppedAt: nil)], corrections: [],
        config: config ?? (hasClients ? Self.config : ConfigHistory(versions: [])), range: range, now: now)
    }

    @MainActor static func model(hasClients: Bool = true) -> DayModel {
      let records = PreviewRecords()
      return DayModel(
        calculation: DaySample(hasClients: hasClients), snapshots: records,
        actions: Actions(corrections: records, observations: PreviewStore(), now: { now }), config: PreviewConfig(),
        now: { now }, time: LocalTime(timeZone: .gmt))
    }

    static func loaded() throws -> LoadedDay {
      try LoadedDay.load(ZoneHistory.day(at: now, in: .gmt), from: DaySample(), now: now, zone: .gmt)
    }

    private static func at(_ hour: Int64, _ minute: Int64) -> Int64 {
      start + (hour * 60 + minute) * ClockMinute.milliseconds
    }

    private static let config: ConfigHistory = {
      let client = { (id: String, name: String, folder: String, projects: [ConfigProject]) in
        ConfigClient(
          id: id, name: name, archived: false, terms: .defaults, projects: projects,
          folders: [ConfigFolder(path: folder, projectID: nil)], sites: [], apps: [])
      }
      let projects = [("website", "Website"), ("shop", "Shop")].map { ConfigProject(id: $0, name: $1, archived: false) }
      let document = Config.empty.replacing(
        clients: [
          client("client-a", "Client A", "/work/client-a", projects),
          client("client-b", "Client B", "/work/client-b", []),
        ], sharedFolders: [ConfigSharedFolder(path: "/work/both")])
      return ConfigHistory(versions: [
        ConfigVersion(
          version: 1, document: document, origin: .file, acceptedAt: 1, appliesFrom: "2026-01-01", undone: false)
      ])
    }()

    private struct Work {
      let session: String
      let folder: String
      let title: String?
      let from: Int64
      let until: Int64
      let agent: ClosedRange<Int64>
    }

    private static let observations: [Observation] = {
      let work = [
        Work(
          session: "ses-page", folder: "/work/client-a", title: "Build the pricing page", from: at(8, 40),
          until: at(10, 20), agent: at(9, 0)...at(11, 10)),
        Work(
          session: "ses-stock", folder: "/work/client-b", title: "Repair the stock import", from: at(10, 25),
          until: at(12, 5), agent: at(10, 40)...at(11, 50)),
        Work(
          session: "ses-both", folder: "/work/both", title: "Move the shared styles", from: at(13, 0),
          until: at(13, 50), agent: at(13, 10)...at(14, 40)),
        Work(
          session: "ses-notes", folder: "/play/notes", title: nil, from: at(13, 55), until: at(15, 20),
          agent: at(14, 0)...at(14, 25)),
        Work(
          session: "ses-tools", folder: "/play/notes", title: "Tidy up the build scripts", from: at(16, 10),
          until: at(17, 0), agent: at(16, 15)...at(17, 5)),
      ]
      let minute = Int(ClockMinute.milliseconds)
      var made: [(Int64, ObservationSource, String?, ObservationData)] = [
        (start, .presence, nil, .timezoneChanged(identifier: "GMT"))
      ]
      for work in work {
        made.append(
          (work.from, .server, work.session, .sessionSeen(SessionFacts(directory: work.folder, title: work.title))))
        made.append((work.from, .terminal, work.session, .viewChanged(instanceID: "win-1", focus: .focused)))
        for moment in stride(from: work.from, to: work.until, by: minute) {
          made.append((moment, .terminal, work.session, .viewAlive(instanceID: "win-1")))
          made.append((moment, .presence, nil, .inputMinute(lastInputAt: moment)))
        }
        made.append((work.until, .terminal, work.session, .viewChanged(instanceID: "win-1", focus: .notFocused)))
        made.append((work.agent.lowerBound, .server, work.session, .runStarted))
        for moment in stride(from: work.agent.lowerBound, to: work.agent.upperBound, by: minute) {
          made.append((moment, .server, work.session, .runAlive))
        }
        made.append((work.agent.upperBound, .server, work.session, .runEnded(outcome: .succeeded)))
      }
      for moment in stride(from: at(17, 10), to: at(17, 40), by: minute) {
        made.append((moment, .presence, nil, .inputMinute(lastInputAt: moment)))
      }
      return made.enumerated().map { place, one in
        Observation(id: "sample-\(place)", source: one.1, at: one.0, sessionID: one.2, data: one.3)
      }
    }()
  }
#endif
