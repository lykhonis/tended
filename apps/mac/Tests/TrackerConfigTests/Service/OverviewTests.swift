import Foundation
import Testing
import TrackerConfig
import TrackerCore

/// `status.yaml`, the notice and the layout.
@Suite struct OverviewTests {
  private static let first = handText(rate: "100")

  private func bench(_ text: String = first, _ document: ConfigDocument = sample(rate: 100)) throws -> ServiceBench {
    try ServiceBench([(document, text)], file: text, kept: text)
  }

  @Test func theStatusHasTheShapeOfTheGuide() async throws {
    let bench = try bench()
    let service = bench.service()
    bench.disk.save(handText(rate: "110.00"))
    try await service.look()
    #expect(
      bench.disk.text(.status) == """
        # Written by the app. An edit of this file has no effect.
        state: current
        writtenAt: "2026-05-04T13:00:02Z"
        fileSHA256: "\(sha(handText(rate: "110.00")))"
        fileInForce: true
        version: 2
        appliesFrom: "2026-05-05"
        changes:
        - path: "/clients/client-a/rate"
          before: "100"
          after: "110"
        issues: []
        conflict: []

        """)
  }

  @Test func anIssueHasItsPlace() async throws {
    let bench = try bench()
    bench.disk.save("version: 1\nclients:\n  - id: client-a\n    name: Client A\n    rat: 5\n")
    try await bench.service().look()
    let text = try #require(bench.disk.text(.status))
    #expect(
      text.contains("- code: \"unknownKey\"\n  line: 5\n  column: 5\n  path: \"/clients/client-a/rat\"\n  detail: \""))
  }

  @Test func aSideWithoutAValueIsNull() async throws {
    let bench = try bench()
    bench.disk.save(handText(rate: "100", folder: "/example/work"))
    try await bench.service().look()
    #expect(try #require(bench.disk.text(.status)).contains("  before: null\n  after: \"/example/work\"\n"))
  }

  @Test func theLayoutIsThatOfTheApp() async throws {
    let bench = try bench()
    let service = bench.service()
    _ = try await service.submit(sample(rate: 110), appliesFrom: nil, versionInForce: 1)
    #expect(await service.overview.fileDiffersFromAppLayout == false)
    bench.disk.save(appText(sample(rate: 110)) + "# a comment\n")
    try await service.look()
    #expect(await service.overview.fileDiffersFromAppLayout)
    #expect(bench.store.versions.count == 3)
  }

  @Test func theNoticeIsThatOfTheVersionInForce() async throws {
    let bench = try bench()
    let service = bench.service()
    try await service.look()
    #expect(await service.overview.notice == nil)
    _ = try await service.submit(sample(rate: 110), appliesFrom: "2026-04-01", versionInForce: 1)
    #expect(await service.overview.notice?.appliesFrom == "2026-04-01")
    _ = try await service.applyFrom(version: 2, day: "2026-04-15")
    #expect(await service.overview.notice?.appliesFrom == "2026-04-15")
    #expect(try bench.statusText("appliesFrom") == "2026-04-15")
    _ = try await service.undo(version: 2, versionInForce: 2)
    #expect(await service.overview.notice == nil)
  }

  /// The change from before the start gives none: the owner was told of it then.
  @Test func anUndoBringsBackTheNoticeOfTheChangeBeforeIt() async throws {
    let bench = try bench()
    let service = bench.service()
    _ = try await service.submit(sample(rate: 110), appliesFrom: nil, versionInForce: 1)
    let notice = await service.overview.notice
    #expect(notice?.version == 2)
    _ = try await service.submit(sample(rate: 120), appliesFrom: nil, versionInForce: 2)
    #expect(await service.overview.notice?.version == 3)
    #expect(try await service.undo(version: 3, versionInForce: 3) == .undone(.holds(.version)))
    #expect(await service.overview.notice == notice)
    #expect(try await service.applyFrom(version: 2, day: "2026-04-01") == .applied)
    #expect(await service.overview.notice?.appliesFrom == "2026-04-01")
    #expect(try await service.undo(version: 2, versionInForce: 2) == .undone(.holds(.version)))
    #expect(await service.overview.notice == nil)

    _ = try await service.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 1)
    let next = bench.service()
    _ = try await next.submit(sample(rate: 140), appliesFrom: nil, versionInForce: 4)
    #expect(await next.overview.notice?.version == 5)
    #expect(try await next.undo(version: 5, versionInForce: 5) == .undone(.holds(.version)))
    #expect(await next.overview.notice == nil)
  }

  @Test func theVersionInForceIsTheOneThatUndoTakes() async throws {
    let empty = try ServiceBench().service()
    #expect(await empty.overview.versionInForce == nil)
    let bench = try bench()
    let service = bench.service()
    try await service.look()
    #expect(await service.overview.versionInForce == 1)
    bench.disk.save(handText(rate: "110"))
    try await service.look()
    bench.disk.save(handText(rate: "110", note: "a comment"))
    try await service.look()
    for version in [3, 2, 1] {
      let overview = await service.overview
      #expect(overview.notice?.version == (version > 1 ? 2 : nil))
      #expect(overview.versionInForce == version)
      let file = UndoneFile.holds(version == 1 ? .starter : .version)
      #expect(try await service.undo(version: version, versionInForce: version) == .undone(file))
    }
    #expect(await service.overview.versionInForce == nil)
  }

  private static let recording = CaptureSettings(
    windows: true, chromeTabs: true, excludedApps: ["com.example.chat"], excludedSites: ["bank.example"])

  private func benchThatRecordsFromItsSecondVersion() throws -> ServiceBench {
    let second = handText(rate: "110")
    return try ServiceBench(
      [(sample(rate: 100), Self.first), (sample(rate: 110).replacing(capture: Self.recording), second)], file: second,
      kept: second)
  }

  @Test func whatIsRecordedIsThatOfTheVersionInForce() async throws {
    #expect(try await ServiceBench().service().overview.capture == .defaults)
    let service = try benchThatRecordsFromItsSecondVersion().service()
    #expect(await service.overview.capture == .defaults)
    try await service.look()
    #expect(await service.overview.capture == Self.recording)
    #expect(try await service.undo(version: 2, versionInForce: 2) == .undone(.holds(.version)))
    #expect(await service.overview.versionInForce == 1)
    #expect(await service.overview.capture == .defaults)
  }

  @Test func whileNobodyKnowsTheVersionInForceNothingIsRecorded() async throws {
    let bench = try benchThatRecordsFromItsSecondVersion()
    let service = bench.service()
    try await service.look()
    #expect(await service.overview.capture == Self.recording)
    bench.store.fail([.readAfterRow])
    _ = try await service.submit(sample(rate: 120), appliesFrom: nil, versionInForce: 2)
    #expect(await service.overview.versionInForce == nil)
    #expect(await service.overview.capture == .defaults)
  }

  @Test func aLookThatFailsLeavesWhatIsRecorded() async throws {
    let bench = try benchThatRecordsFromItsSecondVersion()
    let service = bench.service()
    try await service.look()
    bench.store.fail([.read])
    await #expect(throws: StoreFailure.self) { try await service.look() }
    #expect(await service.overview.lookProblem == .storeFailed)
    #expect(await service.overview.versionInForce == 2)
    #expect(await service.overview.capture == Self.recording)
  }

  /// The owner has not seen the new rate yet, and a comment saved after it must not hide it.
  @Test func anEditOfTheLayoutAloneLeavesTheEarlierNotice() async throws {
    let bench = try bench()
    let service = bench.service()
    bench.disk.save(handText(rate: "900"))
    try await service.look()
    _ = try await service.applyFrom(version: 2, day: "2026-04-01")
    let notice = ConfigNotice(
      version: 2, changes: [rateChange("100", "900")], appliesFrom: "2026-04-01", undoLeavesStarter: false)
    for note in ["a comment", "another one"] {
      bench.disk.save(handText(rate: "900", note: note))
      try await service.look()
      #expect(await service.overview.notice == notice)
      #expect(try bench.statusChanges("changes") == notice.changes)
      #expect(try bench.statusText("appliesFrom") == "2026-04-01")
    }
    #expect(try bench.statusText("version") == "4")
    #expect(try await service.undo(version: 4, versionInForce: 4) == .undone(.holds(.version)))
    #expect(await service.overview.notice == notice)
    #expect(try await service.undo(version: 3, versionInForce: 3) == .undone(.holds(.version)))
    #expect(try await service.undo(version: 2, versionInForce: 2) == .undone(.holds(.version)))
    #expect(await service.overview.notice == nil)

    let next = bench.service()
    bench.disk.save(handText(rate: "100", note: "a comment"))
    try await next.look()
    #expect(await next.overview.notice == nil)
  }

  /// The hash is that of the file, so without more an agent would take the text for accepted.
  @Test func aFileThatIsNotInForceIsNeverTakenForIt() async throws {
    let bench = try bench()
    let service = bench.service()
    func expect(_ state: String, _ isInForce: String, file: String?) throws {
      #expect(try bench.statusText("state") == state)
      #expect(try bench.statusText("fileInForce") == isInForce)
      #expect(try bench.statusText("fileSHA256") == file.map(sha))
    }
    let edit = handText(rate: "120")
    bench.disk.save(edit)
    try await service.look()
    try expect("current", "true", file: edit)
    bench.disk.fail([.config])
    #expect(try await service.undo(version: 2, versionInForce: 2) == .undone(.notWritten))
    try expect("current", "false", file: edit)
    bench.disk.save(handText(rate: "140"))
    try await service.look()
    try expect("conflict", "false", file: handText(rate: "140"))
    bench.disk.save(edit)
    bench.disk.fail([])
    try await service.look()
    try expect("current", "true", file: Self.first)
    bench.disk.save(brokenText)
    try await service.look()
    try expect("invalid", "false", file: brokenText)
    bench.disk.fail([.config])
    bench.disk.save(nil)
    try await service.look()
    try expect("missing", "false", file: nil)
  }

  /// Such a file can be of another program, and its keys may be nobody's business.
  @Test func theTextOfALinkedFileStaysOutOfTheStatus() async throws {
    let texts = [
      "version: 1\nsecret-key: 1\n", "secret-key: 1\nsecret-key: 2\n", "secret-key: &a 1\n", "secret-key: !!str a\n",
      "secret-key: {[a]: 1}\n", "secret-key: {a: {a: {a: {a: {a: {a: {a: {a: 1}}}}}}}}\n", "secret-key: *a\n",
    ]
    let bench = try bench()
    let service = bench.service()
    for text in texts {
      bench.disk.put(.text(Data(text.utf8), isLinked: true))
      try await service.look()
      #expect(try bench.statusText("state") == "invalid")
      let status = try #require(bench.disk.text(.status))
      #expect(!status.contains("secret-key"), "\(text)")
      #expect(status.contains("  line: "))
      bench.disk.save(text)
      try await service.look()
      #expect(try #require(bench.disk.text(.status)).contains("secret-key"), "\(text)")
    }
    // Neither do its values, and an `id` is a part of the path below it.
    for text in ["version: 1\nclients:\n- {id: secret-key, name: A, rate: x}\n", "version: 1\n"] {
      bench.disk.put(.text(Data(text.utf8), isLinked: true))
      try await service.look()
      let status = try #require(bench.disk.text(.status))
      #expect(status.contains("  line: "))
      #expect(!status.contains("  path: "), "\(text)")
    }
  }

  /// An agent reads them and the owner does not see them. A refused name never gets this far; a tag character may be a
  /// part of a flag, and a joiner a part of an emoji.
  @Test func whatNobodySeesIsShownAsItsCode() async throws {
    let hidden = "A\u{E0041}\u{E007F}b\u{200D}c\u{FE0F}d\\u200De\u{FFF9}"
    let bench = try bench()
    let service = bench.service()
    func text(_ name: String) -> String {
      Self.first.replacingOccurrences(of: "name: Client A ", with: "name: '\(name)' ")
        + "    folders:\n      - path: '/example/\(name)'\n"
    }
    bench.disk.save(text(hidden))
    try await service.look()
    #expect(bench.store.versions.last?.document.clients.first?.name == hidden)
    let shown = "A\\U000E0041\\U000E007Fb\\u200Dc\\uFE0Fd\\\\u200De\\uFFF9"
    var changes = try bench.statusChanges("changes")
    #expect(changes.contains { $0.path == "/clients/client-a/name" && $0.after == shown })
    #expect(changes.contains { $0.path.contains(shown) && $0.after == "/example/" + shown })
    #expect(!hiddenCharacters(in: try #require(bench.disk.text(.status))))

    bench.disk.save(text("other"))
    try await service.look()
    changes = try bench.statusChanges("changes")
    #expect(changes.contains { $0.before == shown })
    #expect(!hiddenCharacters(in: try #require(bench.disk.text(.status))))
    // The interface gets the text as it is.
    #expect(await service.overview.notice?.changes.contains { $0.before == hidden } == true)
  }

  /// A backslash and a joiner after it are one `Character`.
  @Test func aHiddenCharacterAfterABackslashIsNotTakenForATypedCode() async throws {
    let bench = try bench()
    bench.disk.save(Self.first.replacingOccurrences(of: "name: Client A ", with: "name: 'a\\\u{200D}b' "))
    try await bench.service().look()
    #expect(try bench.statusChanges("changes").map(\.after) == [#"a\\\u200Db"#])
  }

  @Test func whatNobodySeesInAConflictOrAnIssueIsShownAsItsCode() async throws {
    let bench = try bench()
    let service = bench.service()
    bench.disk.fail([.config])
    _ = try await service.submit(sample(rate: 110), appliesFrom: nil, versionInForce: 1)
    bench.disk.save(Self.first.replacingOccurrences(of: "Client A", with: "A\u{E0041}\u{200D}"))
    try await service.look()
    #expect(try bench.statusChanges("conflict").contains { $0.after == "A\\U000E0041\\u200D" })
    #expect(!hiddenCharacters(in: try #require(bench.disk.text(.status))))
    bench.disk.save("version: 1\n\"a\u{202E}\u{E0041}\u{200D}\\u0007\": 1\n")
    try await service.look()
    #expect(try bench.statusText("state") == "conflict")
    #expect(!hiddenCharacters(in: try #require(bench.disk.text(.status))))
    #expect(try #require(bench.disk.text(.status)).contains("\\\\u202E\\\\U000E0041\\\\u200D\\\\u0007"))
  }

  private func hiddenCharacters(in text: String) -> Bool {
    text.unicodeScalars.contains { scalar in
      scalar != "\n"
        && (scalar.properties.isDefaultIgnorableCodePoint
          || [.control, .format].contains(scalar.properties.generalCategory))
    }
  }
}
