import Foundation
import Synchronization
import Testing
import TrackerCore
import TrackerTestSupport

@testable import TrackerConfig

/// Random sequences of submits, undos, moved days, edits, deletions, files that cannot be read, choices, failed writes,
/// failed stores, journeys and stops, some of them in the middle of a look or of a write. `Journal` tells what must be in force and in the file.
@Suite struct RandomSequenceTests {
  private static let captures = [
    CaptureSettings(windows: true, chromeTabs: false, excludedApps: [], excludedSites: ["bank.example"]),
    CaptureSettings(windows: false, chromeTabs: true, excludedApps: ["com.example.chat"], excludedSites: []),
  ]
  private static let edits: [String] =
    (100...103).flatMap { rate in
      [handText(rate: "\(rate)"), appText(sample(rate: Decimal(rate))), handText(rate: "\(rate)", second: true)]
    } + captures.map { handText(rate: "100", capture: $0) } + [
      emptyText, brokenText, String(handText(rate: "100").dropLast(8)), "", handText(rate: "-1"),
    ]

  /// The status names each by another text.
  private static let unreadable: [ConfigFileContent] = [
    .unreadable(.tooLarge, identity(size: 1)), .unreadable(.notAFile, identity(size: 2)),
  ]
  private static let days: [LocalDay] = ["2026-01-01", "2026-05-04", "2026-12-31"]
  private static let zones = ["Pacific/Auckland", "America/Los_Angeles", "Asia/Kolkata", "GMT"]

  @Test(arguments: 0..<1500 as Range<UInt64>)
  func nothingIsLostComesBackOrIsWrittenOverUnseen(seed: UInt64) async throws {
    var random = SeededGenerator(seed: seed)
    let journal = Journal()
    let bench = try ServiceBench(onChange: { journal.add($0) })
    func isLucky(_ outOf: Int) -> Bool { Int.random(in: 0..<outOf, using: &random) == 0 }
    func edit() -> ConfigFileContent {
      if isLucky(8) { return Self.unreadable.randomElement(using: &random) ?? .missing }
      if isLucky(3) { return .text(Data((journal.inForce + "# a comment\n").utf8)) }
      return isLucky(5) ? .missing : .text(Data((Self.edits.randomElement(using: &random) ?? "").utf8))
    }
    func day() -> LocalDay { Self.days.randomElement(using: &random) ?? today }

    if isLucky(2) { bench.disk.put(edit()) }
    var power = Power()
    var service = bench.service(power)
    let running = Running(service)
    /// Whether the service has looked at the file and learns of each change.
    var isWatching = (try? await service.start()) != nil
    await bench.settle(service)
    var steps: [String] = []
    var checked = bench.store.versions.count

    for _ in 0..<Int.random(in: 1...25, using: &random) {
      bench.disk.fail(isLucky(3) ? [.config] : [])
      bench.store.fail(
        isLucky(4)
          ? [[.appendVersion], [.appendAction], [.keepHash], [.read], [.readAfterRow]].randomElement(using: &random)
            ?? [] : [])
      if isLucky(6) {
        let text = edit()
        steps.append("save before a rename: \(text)")
        bench.disk.beforeReplacing { bench.disk.put(text) }
      }
      if isLucky(6) {
        let text = edit()
        steps.append("save during a wait: \(text)")
        bench.clock.during(TestClock.second) { await running.service.run { bench.disk.put(text) } }
      }
      if isLucky(6) { power.cut(afterSteps: Int.random(in: 0...4, using: &random)) }

      if isLucky(6) {
        let document = sample(rate: Decimal(Int.random(in: 100...103, using: &random)))
        steps.append("submit during a wait")
        bench.clock.during(TestClock.second) {
          _ = try? await running.service.submit(document, appliesFrom: nil, versionInForce: journal.latest)
        }
      }
      if isLucky(4) { bench.clock.pass(milliseconds: Int64.random(in: 0...100_000_000, using: &random)) }
      if isLucky(6) { bench.zone.move(to: Self.zones.randomElement(using: &random) ?? "GMT") }
      bench.disk.keepSilent(isLucky(2))

      // A day moved while the file could not be settled is rare, and once hid an edit.
      let isUnsettled = await service.overview.lookProblem != nil
      let step = isUnsettled && isLucky(2) ? 6 : Int.random(in: 0..<9, using: &random)
      steps.append("step \(step)")
      let submitted = journal.submitted
      switch step {
      case 0, 1:
        let capture = isLucky(3) ? Self.captures.randomElement(using: &random) : nil
        let document = sample(rate: Decimal(Int.random(in: 100...103, using: &random)), second: isLucky(3))
          .replacing(capture: capture)
        let day = isLucky(3) ? day() : nil
        let result = try? await service.submit(document, appliesFrom: day, versionInForce: journal.latest)
        if case .accepted(let version) = result {
          #expect(journal.submitted == submitted + 1)
          #expect(bench.store.versions[version - 1].source == appText(document))
          #expect(bench.store.versions[version - 1].applyFrom == day)
        } else if power.isOn {
          #expect(journal.submitted == submitted)
        }
      case 2, 3:
        let latest = journal.latest
        let taken = isLucky(2) ? latest : journal.latestChange
        let below = journal.latest(below: taken ?? 1)
        let undo = await service.undo(taken ?? 1) { journal.latest }
        if case .undone = undo.result {
          #expect(undo.latest == below, "after \(steps) \(journal.log)")
        } else if power.isOn {
          #expect(undo.latest == latest, "after \(steps) \(journal.log)")
        }
        #expect(taken == nil || undo.result != .notLatest, "after \(steps) \(journal.log)")
      case 4, 5:
        let text = edit()
        steps.append("save \(text)")
        await service.run { bench.disk.put(text) }
        if isLucky(2) { try? await service.look() }
      case 6:
        let version = max(1, ((isLucky(3) ? journal.latest : journal.latestChange) ?? 1) - (isLucky(4) ? 1 : 0))
        let isLatestChange = version == journal.latestChange
        // Nothing is given when the store fails or the service is stopped.
        let present = localDay(bench.clock.now, bench.zone.value)
        let day = ["2026-01-01", "2026-05-04", present, "2026-12-31"].randomElement(using: &random) ?? present
        if let move = try? await service.move(version, to: day, { (bench.store.history, journal) }) {
          #expect(move.result == (isLatestChange ? .applied : .notLatest), "after \(steps) \(journal.log)")
          if move.result == .applied { expectAsShown(move, "after \(steps) \(journal.log)") }
        }
      case 7:
        // Only a text that was shown as invalid may go.
        let overview = await service.overview
        journal.choosing(givingUp: overview.state == .invalid ? try bench.shown(among: journal.saved) : nil)
        _ = try? await service.restoreShownFile()
      default:
        guard let conflict = await service.overview.conflict else { break }
        let side = isLucky(2) ? ConflictSide.file : .app
        journal.choosing(givingUp: side == .app ? try bench.shown(among: journal.saved) : nil, file: side == .file)
        _ = try? await service.resolveConflict(keep: side, file: conflict.file)
      }
      journal.choosing()
      await bench.settle(service)
      if isWatching, power.isOn { try await expectNothingIsHidden(bench, service, journal, steps) }
      if isLucky(3) { try await expectShown(bench, service, power, journal, steps) }
      if !power.isOn || isLucky(10) {
        steps.append("stop")
        power.cut()
        await bench.settle(service)
        bench.disk.feed.close()
        power = Power()
        service = bench.service(power)
        running.replace(with: service)
        journal.serviceStarts()
        bench.disk.hasUntoldChange = false
        isWatching = (try? await service.start()) != nil
        await bench.settle(service)
      }
      for stored in bench.store.versions.dropFirst(checked) {
        #expect(stored.acceptedDay == localDay(stored.acceptedAt, bench.zone.value))
      }
      checked = bench.store.versions.count
      try #require(journal.problems.isEmpty, "\(journal.problems) after \(steps) \(journal.log)")
    }

    power.cut()
    try await expectRest(bench, journal, steps)
  }

  /// The preview is the history that follows, and both give the rates that the journal does.
  private func expectAsShown(_ move: Move, _ steps: String) {
    #expect(move.before.movingLatestChange(to: move.day) == move.after, "\(steps)")
    for (day, rates) in move.rates {
      #expect(rate(in: move.before.movingLatestChange(to: move.day), on: day) == rates.after, "\(day) \(steps)")
      #expect(rate(in: move.after, on: day) == rates.after, "\(day) \(steps)")
      #expect(rate(in: move.before.withoutLatestChange(), on: day) == rates.without, "\(day) \(steps)")
    }
  }

  /// By the calendar of the place, told in another way than the service does.
  private func localDay(_ time: Int64, _ zone: TimeZone) -> LocalDay {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let parts = calendar.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(time) / 1_000))
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
  }

  /// Whatever failed: nothing that is no longer true is shown, and no edit waits without a word. No look comes before
  /// this, because it would make good what is wrong.
  private func expectNothingIsHidden(
    _ bench: ServiceBench, _ service: ConfigService, _ journal: Journal, _ steps: [String]
  ) async throws {
    let overview = await service.overview
    if let version = overview.versionInForce {
      #expect(version == journal.latest, "after \(steps) \(journal.log)")
      #expect(overview.capture == journal.capture, "after \(steps) \(journal.log)")
    } else {
      #expect(overview.capture == .defaults, "after \(steps) \(journal.log)")
    }
    if let notice = overview.notice {
      #expect(notice.version == journal.notice?.version, "after \(steps) \(journal.log)")
      #expect(notice.appliesFrom == journal.notice?.day, "after \(steps) \(journal.log)")
    }
    if try bench.statusText("fileInForce") == "true" {
      #expect(try bench.statusText("fileSHA256") == sha(journal.inForce), "after \(steps) \(journal.log)")
    }
    if overview.state == .current, overview.lookProblem == nil, !overview.fileWriteFailed, !bench.disk.hasUntoldChange {
      #expect(journal.edit == nil || journal.edit == journal.inForce, "after \(steps) \(journal.log)")
    }
  }

  /// After a look that nothing disturbed, the owner and an agent are told what the journal says.
  private func expectShown(
    _ bench: ServiceBench, _ service: ConfigService, _ power: Power, _ journal: Journal, _ steps: [String]
  ) async throws {
    guard power.isOn else { return }
    bench.store.fail([])
    let hadUntoldChange = bench.disk.hasUntoldChange
    bench.disk.hasUntoldChange = false
    guard (try? await service.look()) != nil, power.isOn else {
      bench.disk.hasUntoldChange = hadUntoldChange
      return
    }
    await bench.settle(service)
    guard power.isOn else { return }
    let overview = await service.overview
    #expect(overview.notice?.version == journal.notice?.version, "after \(steps) \(journal.log)")
    #expect(overview.notice?.appliesFrom == journal.notice?.day, "after \(steps) \(journal.log)")
    #expect(try bench.statusText("appliesFrom") == journal.appliesFrom, "after \(steps) \(journal.log)")
    #expect(overview.versionInForce == journal.latest, "after \(steps) \(journal.log)")
    #expect(overview.capture == journal.capture, "after \(steps) \(journal.log)")
    #expect(try bench.statusText("version") == journal.latest.map(String.init))
    if overview.state == .current, overview.lookProblem == nil, !overview.fileWriteFailed {
      #expect(try bench.statusText("fileSHA256") == sha(journal.inForce), "after \(steps) \(journal.log)")
    }
  }

  /// Nobody interferes any more. The next start settles everything that needs no choice of the owner.
  private func expectRest(_ bench: ServiceBench, _ journal: Journal, _ steps: [String]) async throws {
    bench.disk.keepSilent(false)
    bench.disk.fail([])
    bench.store.fail([])
    bench.disk.beforeReplacing {}
    bench.clock.forgetWork()
    journal.serviceStarts()
    let service = bench.service()
    try await service.start()
    await bench.settle(service)
    #expect(journal.problems.isEmpty, "\(journal.problems) after \(steps) \(journal.log)")
    let state = await service.overview.state
    #expect(state != .missing)
    if state == .current {
      #expect(bench.disk.text() == journal.inForce, "after \(steps) \(journal.log)")
      #expect(bench.store.hash == sha(journal.inForce), "after \(steps) \(journal.log)")
      #expect(journal.edit == nil, "after \(steps) \(journal.log)")
    } else {
      #expect(bench.disk.text() == journal.edit, "after \(steps) \(journal.log)")
      #expect((state == .conflict) == journal.isWriteOpen, "after \(steps) \(journal.log)")
    }
    #expect(await service.overview.lookProblem == nil)
    #expect(await service.overview.notice?.version == journal.notice?.version)
    #expect(try bench.statusText("fileInForce") == (state == .current ? "true" : "false"))
    #expect(try bench.statusText("appliesFrom") == journal.appliesFrom, "after \(steps) \(journal.log)")
    #expect(try bench.statusText("version") == journal.latest.map(String.init))
    let history = try bench.store.connection(Power()).configHistory()
    #expect(history.inForce?.version == journal.latest)
  }
}

extension ConfigService {
  /// Between two steps of the service, so that the order of what happens is certain.
  fileprivate func run(_ work: @Sendable () -> Void) { work() }

  fileprivate func undo(
    _ version: Int, _ latest: @Sendable () -> Int?
  ) async -> (result: UndoResult?, latest: Int?) {
    let result = try? await undo(version: version, versionInForce: latest() ?? version)
    return (result, latest())
  }

  /// Nothing comes between the move and what is read before and after it.
  fileprivate func move(
    _ version: Int, to day: LocalDay, _ read: @Sendable () -> (ConfigHistory, Journal)
  ) async throws -> Move {
    let (before, journal) = read()
    let result = try await applyFrom(version: version, day: day)
    let days = [
      "2025-12-31", "2026-01-01", "2026-05-03", "2026-05-04", today, "2026-06-01", "2026-12-30", "2026-12-31",
    ]
    return Move(
      day: day, result: result, before: before, after: read().0,
      rates: (days + [day]).map { ($0, (journal.rate(on: $0), journal.rate(on: $0, withoutLatestChange: true))) })
  }
}

private struct Move: Sendable {
  let day: LocalDay
  let result: ApplyFromResult
  let before: ConfigHistory
  let after: ConfigHistory
  /// By the journal, for some days.
  let rates: [(day: LocalDay, rates: (after: Decimal?, without: Decimal?))]
}

/// The service that runs now, for what happens during a wait.
private final class Running: Sendable {
  private let current: Mutex<ConfigService>
  var service: ConfigService { current.withLock { $0 } }

  init(_ service: ConfigService) { current = Mutex(service) }
  func replace(with service: ConfigService) { current.withLock { $0 = service } }
}

extension ServiceBench {
  /// The text that the status describes. The file can hold another one by now.
  fileprivate func shown(among texts: [String]) throws -> String? {
    if let hash = try statusText("fileSHA256") { return texts.first { sha($0) == hash } }
    let isTooLarge = disk.text(.status)?.contains("far too large") == true
    return texts.first { $0.hasPrefix("unreadable: \(isTooLarge ? UnreadableFile.tooLarge : .notAFile)") }
  }
}
