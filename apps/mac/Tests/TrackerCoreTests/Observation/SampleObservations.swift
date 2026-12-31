import TrackerCore

/// The observations of `packages/fixtures/spool/v1/valid.jsonl`, in the order of its lines.
enum SampleObservations {
  static let all = server + terminal + imported + presence + manual + window

  /// One observation for each field that holds a time, with `time` in that field.
  static func withEachTime(_ time: Int64) -> [Observation] {
    [
      Observation(id: "id-1", source: .server, at: time, sessionID: first, data: .runStarted),
      make("id-2", .server, 1, first, .sessionSeen(SessionFacts(createdAt: time))),
      make("id-3", .server, 1, first, .resultViewed(finishedAt: time)),
      make("id-4", .presence, 1, nil, .inputMinute(lastInputAt: time)),
    ]
  }

  /// One observation for each field that holds a count, with `count` in that field.
  static func withEachCount(_ count: Int) -> [Observation] {
    [
      make("id-1", .server, 1, first, .responseFinished(outputTokens: count)),
      make("id-2", .server, 1, nil, .spoolDropped(count: count, reason: .writeFailed)),
    ]
  }

  private static let first = "ses_sample0000000000000000001"
  private static let second = "ses_sample0000000000000000002"
  private static let third = "ses_sample0000000000000000003"
  private static let project = "prj_sample000000000000000001"
  private static let permission = "per_sample000000000000000001"
  private static let form = "frm_sample000000000000000001"
  private static let terminalID = "5f4e3d2c1b0a"

  private static let server = [
    make("opened-0a1b2c3d4e5f", .server, 1, nil, .spoolOpened),
    event(
      101, 2, first,
      .sessionSeen(
        SessionFacts(
          directory: "/work/sample", projectID: project, title: "Sample title", createdAt: 1_768_467_602_000))),
    event(102, 3, first, .promptSent(messageID: "msg_sample000000000000000002", automation: false)),
    event(103, 4, first, .runStarted),
    event(
      104, 5, second,
      .sessionSeen(
        SessionFacts(
          directory: "/work/sample", projectID: project, parentID: first, title: "Sample subagent",
          createdAt: 1_768_467_605_000))),
    event(105, 6, third, .promptSent(messageID: "msg_sample000000000000000004", automation: true)),
    make(
      "seen-evt_sample00000000000000000105", .server, 6, third,
      .sessionSeen(SessionFacts(directory: "/work/sample", projectID: project, createdAt: 1_768_467_540_000))),
    make("alive-ses_sample0000000000000000001-29474460", .server, 8, first, .runAlive),
    event(106, 9, first, .ownerAsked(requestID: permission, type: .permission)),
    event(107, 10, first, .ownerAnswered(requestID: permission, type: .permission)),
    event(108, 11, first, .ownerAsked(requestID: form, type: .form)),
    event(109, 12, first, .ownerAnswered(requestID: form, type: .form)),
    event(110, 13, first, .responseFinished(outputTokens: 345)),
    event(111, 14, first, .runEnded(outcome: .succeeded)),
    event(112, 15, second, .runEnded(outcome: .failed)),
    event(113, 16, third, .runEnded(outcome: .interrupted)),
    event(114, 17, first, .resultViewed(finishedAt: 1_768_467_616_000)),
    event(115, 18, first, .sessionSeen(SessionFacts(title: "Größe 測試 \"quoted\" \\ line\nbreak"))),
    event(
      116, 19, first,
      .sessionSeen(SessionFacts(directory: "/work/other", projectID: "prj_sample000000000000000002"))),
    event(117, 20, third, .sessionRemoved),
    make("dropped-0a1b2c3d4e5f-1", .server, 21, nil, .spoolDropped(count: 1, reason: .writeFailed)),
    make("dropped-0a1b2c3d4e5f-2", .server, 22, nil, .spoolDropped(count: 2, reason: .sizeLimit)),
    make("dropped-0a1b2c3d4e5f-3", .server, 23, nil, .spoolDropped(count: 3, reason: .oversized)),
    make("dropped-0a1b2c3d4e5f-4", .server, 24, nil, .spoolDropped(count: 4, reason: .unexpectedEvent)),
    make("dropped-0a1b2c3d4e5f-5", .server, 25, nil, .spoolDropped(count: 5, reason: .callFailed)),
    make("closed-0a1b2c3d4e5f", .server, 26, nil, .spoolClosed),
  ]

  private static let terminal = [
    make("opened-5f4e3d2c1b0a", .terminal, 27, nil, .spoolOpened),
    make("tui-5f4e3d2c1b0a-1", .terminal, 28, nil, .viewChanged(instanceID: terminalID, focus: .unknown)),
    make("tui-5f4e3d2c1b0a-2", .terminal, 29, first, .viewChanged(instanceID: terminalID, focus: .focused)),
    make("tui-5f4e3d2c1b0a-3", .terminal, 30, first, .viewAlive(instanceID: terminalID)),
    make("tui-5f4e3d2c1b0a-4", .terminal, 31, first, .viewChanged(instanceID: terminalID, focus: .notFocused)),
    make("tui-5f4e3d2c1b0a-5", .terminal, 32, nil, .viewClosed(instanceID: terminalID)),
    make("dropped-5f4e3d2c1b0a-1", .terminal, 33, nil, .spoolDropped(count: 2, reason: .writeFailed)),
    make("closed-5f4e3d2c1b0a", .terminal, 34, nil, .spoolClosed),
  ]

  private static let imported = [
    make(
      "imp-sample-1", .historyImport, 35, first,
      .sessionSeen(
        SessionFacts(
          directory: "/work/sample", projectID: project, title: "Sample title", createdAt: 1_768_467_600_000))),
    make(
      "imp-sample-2", .historyImport, 36, first,
      .promptSent(messageID: "msg_sample000000000000000005", automation: false)),
    make("imp-sample-3", .historyImport, 37, first, .runStarted),
    make("imp-sample-4", .historyImport, 38, first, .runAlive),
    make("imp-sample-5", .historyImport, 39, first, .runEnded(outcome: .unknown)),
  ]

  private static let presence = [
    make("input-29474460", .presence, 0, nil, .inputMinute(lastInputAt: 1_768_467_645_000)),
    make("00000000-0000-4000-8000-000000000001", .presence, 41, nil, .screenLocked),
    make("00000000-0000-4000-8000-000000000002", .presence, 42, nil, .screenUnlocked),
    make("00000000-0000-4000-8000-000000000003", .presence, 43, nil, .systemSlept),
    make("00000000-0000-4000-8000-000000000004", .presence, 44, nil, .systemWoke),
    make("00000000-0000-4000-8000-000000000005", .presence, 45, nil, .timezoneChanged(identifier: "Europe/Lisbon")),
  ]

  private static let manual = [
    make(
      "00000000-0000-4000-8000-000000000006", .manual, 46, nil,
      .pinStarted(clientID: "client-sample", projectID: "project-sample")),
    make("00000000-0000-4000-8000-000000000007", .manual, 47, nil, .pinEnded),
    make(
      "00000000-0000-4000-8000-000000000008", .manual, 48, nil, .pinStarted(clientID: "client-sample", projectID: nil)),
  ]

  private static let window = [
    make(
      "00000000-0000-4000-8000-000000000009", .window, 49, nil,
      .windowFront(
        .shown(
          ShownWindow(
            app: "com.example.browser", appName: "Browser", title: "Sample story", document: nil, documentKind: nil,
            address: WebAddress(scheme: "https", host: "news.example", port: 8443, path: "/story"), webApp: nil)))),
    make("00000000-0000-4000-8000-000000000010", .window, 50, nil, .windowFront(.withheld)),
    make("00000000-0000-4000-8000-000000000011", .window, 51, nil, .windowFront(.none)),
  ]

  private static func event(
    _ number: Int, _ second: Int64, _ sessionID: String, _ data: ObservationData
  ) -> Observation {
    make("evt_sample00000000000000000\(number)", .server, second, sessionID, data)
  }

  private static func make(
    _ id: String, _ source: ObservationSource, _ second: Int64, _ sessionID: String?, _ data: ObservationData
  ) -> Observation {
    Observation(id: id, source: source, at: 1_768_467_600_000 + second * 1000, sessionID: sessionID, data: data)
  }
}
