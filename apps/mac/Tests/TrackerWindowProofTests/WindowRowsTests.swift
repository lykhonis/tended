import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@testable import TrackerWindowProof

@Suite(.timeLimit(.minutes(2))) struct WindowRowsTests {
  private static let certificate = Certificate(name: "Sample Signing", hash: "AA11")

  private static let windowRows: [ProofRow] = [.frontWindow, .editor, .cost]

  private let folder: TemporaryFolder

  init() throws {
    folder = try TemporaryFolder(prefix: "window-rows")
  }

  private func desk(
    installed: Set<ProofApp> = Set(ProofApp.allCases), faults: Set<FakeDesk.Fault> = [], load: Double = 0.001,
    startingAt now: Int64 = 1_767_600_000_000
  ) -> FakeDesk {
    FakeDesk(
      invented: "\(folder.path)/invented", installed: installed, faults: faults, load: load, startingAt: now)
  }

  private func run(
    _ row: ProofRow, after earlier: [ProofRow] = [], on desk: FakeDesk, isAdHoc: Bool = false, allowedAfter: Int? = 0,
    minutes: Int = 4
  ) async throws -> (result: String, seen: String) {
    let bundle = SignedBundle(
      build: "b1", identifier: "dev.example.proof", certificate: isAdHoc ? nil : Self.certificate)
    let arguments = ProofArguments(
      rows: Set(earlier + [row]), isDry: false, minutes: minutes, output: folder.path,
      results: "\(folder.path)/results.md",
      bundle: bundle)
    let system = FakeSystem(allowedAfter: allowedAfter, desk: desk)
    try await ProofRun(arguments: arguments, system: system.system).run()
    #expect(system.prompts.allSatisfy { !$0 })
    #expect(!desk.read.contains(FakeDesk.ownersApp))
    #expect(!desk.acted.contains(FakeDesk.ownersApp))
    #expect(FileManager.default.fileExists(atPath: desk.invented) == !desk.running.isEmpty)
    try expectOnlyFixedWords()
    let line = try #require(
      folder.text("results.md").split(separator: "\n").first { $0.hasPrefix("| \(row.rawValue) |") })
    let cells = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    return (cells[2], cells[3])
  }

  private func expectOnlyFixedWords() throws {
    let results = try folder.text("results.md")
    for word in ["Tended proof", "Private", "diary", "/", "“"] { #expect(!results.contains(word)) }
    for entry in try folder.entries() where entry.hasSuffix(".jsonl") {
      #expect(try !folder.text(entry).contains("rivate"))
    }
  }

  private func recording(_ name: String) throws -> [TimedReading] {
    try folder.text("recordings/\(name).jsonl").split(separator: "\n")
      .map { try JSONDecoder().decode(TimedReading.self, from: Data($0.utf8)) }
  }

  @Test(
    arguments: [
      (.frontWindow, ["2-textedit", "2-vscode"]), (.editor, ["3-vscode"]), (.cost, ["8-switching"]),
    ] as [(ProofRow, [String])])
  func aRowThatSeesWhatItExpectsPassesAndIsRecorded(row: ProofRow, recordings: [String]) async throws {
    let desk = self.desk()
    let (result, seen) = try await run(row, on: desk)
    #expect(result == "passed", "\(seen)")
    #expect(desk.running.isEmpty)
    #expect(try folder.entries() == ["recordings"] + recordings.map { "recordings/\($0).jsonl" } + ["results.md"])
    for name in recordings {
      #expect(try recording(name).contains { if case .reading = $0.content { true } else { false } })
    }
  }

  @Test(arguments: windowRows)
  func withoutTheCertificateOrThePermissionNothingIsStarted(row: ProofRow) async throws {
    for (isAdHoc, allowedAfter, words) in [(true, 0, "ad hoc"), (false, nil, "Accessibility")] as [(Bool, Int?, String)]
    {
      let desk = self.desk()
      let (result, seen) = try await run(row, on: desk, isAdHoc: isAdHoc, allowedAfter: allowedAfter)
      #expect(result == "skipped")
      #expect(seen.contains(words))
      #expect(desk.started == 0)
      #expect(try folder.entries() == ["results.md"])
    }
  }

  @Test(arguments: windowRows)
  func anAppThatIsNotInstalledIsSkipped(row: ProofRow) async throws {
    let (result, seen) = try await run(row, on: desk(installed: []))
    #expect(result == "skipped")
    #expect(seen.contains("not installed"))
  }

  @Test func noTerminalIsStarted() async throws {
    let desk = self.desk()
    let (result, seen) = try await run(.terminal, on: desk)
    #expect(result == "skipped")
    #expect(seen.contains("iTerm (skipped): Not started") && seen.contains("Ghostty (skipped): Not started"))
    #expect(desk.started == 0)
  }

  @Test func theCostWithoutATerminalSaysThatTheIntervalIsNotKnown() async throws {
    let desk = self.desk()
    let (_, seen) = try await run(.cost, on: desk)
    #expect(seen.contains("Not started"))
    #expect(seen.contains("The interval for titles is not known yet"))
    #expect(seen.contains("over 4 minutes"))
    #expect(desk.launches.map(\.app) == [.textEdit, .vsCode])
  }

  @Test func withoutTheCodeEditorTheCostIsMeasuredBetweenTwoTexts() async throws {
    let desk = self.desk(installed: [.textEdit])
    let (result, _) = try await run(.cost, on: desk)
    #expect(result == "passed")
    #expect(desk.launches.map(\.app) == [.textEdit, .textEdit])
  }

  @Test(
    arguments: windowRows,
    [.showsPrivateDocument, .showsPrivateTitle, .showsPrivateTitleBesideItsDocument] as [FakeDesk.Fault])
  func aWindowThatIsNotTheProofsEndsThePartAndLeavesNoTrace(row: ProofRow, fault: FakeDesk.Fault) async throws {
    let desk = self.desk(faults: [fault])
    let start = desk.now
    let (result, seen) = try await run(row, on: desk)
    #expect(result == "failed")
    #expect(seen.contains("It showed a window that is not the proof's"))
    #expect(!seen.contains("left open"))
    #expect(desk.now - start < 10_000)
    #expect(desk.launches.count == (row == .frontWindow ? 2 : 1))
    #expect(desk.running.isEmpty)
  }

  @Test(arguments: windowRows, [[.staysOpen], [.staysOpen, .showsPrivateDocument]] as [Set<FakeDesk.Fault>])
  func anAppThatDoesNotQuitIsLeftOpenAndNamedByTheNextRun(row: ProofRow, faults: Set<FakeDesk.Fault>) async throws {
    let desk = self.desk(faults: faults)
    let (result, seen) = try await run(row, on: desk)
    #expect(result == "failed")
    #expect(seen.contains("asked to quit and was left open"))
    #expect(!desk.running.isEmpty)
    let actedBefore = desk.acted

    _ = try await run(.terminal, on: desk)
    let line = try #require(
      folder.text("results.md").split(separator: "\n").first { $0.hasPrefix("Still open from an earlier run: ") })
    #expect(line.contains(row == .editor ? "VS Code" : "TextEdit"))
    #expect(desk.acted == actedBefore)

    for processID in desk.running { desk.close(processID) }
    _ = try await run(.terminal, on: desk)
    #expect(try !folder.text("results.md").contains("Still open"))
  }

  @Test(arguments: [(1, false), (2, true), (nil, false)] as [(Int64?, Bool)])
  func onlyTheSameProcessIsNamedAsStillOpen(startTime: Int64?, isNamed: Bool) async throws {
    let desk = self.desk()
    desk.runs(77, since: startTime)
    try folder.write(
      #"[{"app":"textedit","processID":77,"startTime":2,"folder":"/sample/folder"}]"#, to: "started-apps.json")
    _ = try await run(.terminal, on: desk)
    #expect(try folder.text("results.md").contains("Still open from an earlier run: TextEdit") == isNamed)
    #expect(!desk.acted.contains(77))
  }

  @Test func aListOfStartedAppsThatCannotBeReadIsSaidAndStays() async throws {
    try folder.write("no JSON", to: "started-apps.json")
    let desk = self.desk()
    let (result, _) = try await run(.editor, on: desk)
    #expect(result == "failed")
    #expect(try folder.text("results.md").contains("Still open from an earlier run: not known"))
    #expect(try folder.text("started-apps.json") == "no JSON")
    #expect(desk.running.isEmpty)
  }

  private func inventedFolders(_ desk: FakeDesk) throws -> Int {
    try FileManager.default.contentsOfDirectory(atPath: desk.invented).count
  }

  @Test func whatAnOpenAppUsesStaysForLaterRowsAndLaterRunsUntilItEnds() async throws {
    let desk = self.desk(faults: [.staysOpen])
    _ = try await run(.cost, after: [.editor], on: desk)
    #expect(desk.launches.map(\.app) == [.vsCode, .textEdit, .vsCode])
    #expect(try inventedFolders(desk) == 2)
    let places = desk.launches.compactMap { $0.environment["VSCODE_PORTABLE"] }
    let texts = desk.launches.flatMap(\.documents)
    for place in places { try Data("Unsaved".utf8).write(to: URL(filePath: "\(place)/kept.txt")) }

    _ = try await run(.editor, on: desk)
    #expect(try inventedFolders(desk) == 3)
    for path in places.map({ "\($0)/kept.txt" }) + texts {
      #expect(FileManager.default.fileExists(atPath: path))
    }

    desk.close(1)
    _ = try await run(.terminal, on: desk)
    #expect(try inventedFolders(desk) == 2)
    #expect(!FileManager.default.fileExists(atPath: places[0]))
    for processID in desk.running { desk.close(processID) }
    _ = try await run(.terminal, on: desk)
  }

  @Test func theFolderOfAnAppThatEndsLateGoesInTheSameRun() async throws {
    let desk = self.desk(faults: [.quitsAfterAMinute])
    let (_, seen) = try await run(.cost, after: [.editor], on: desk)
    #expect(seen.contains("left open"))
    #expect(desk.running == [2, 3])
    #expect(try inventedFolders(desk) == 1)
  }

  @Test(arguments: [false, true])
  func anAppThatCannotBeListedIsStillAskedToQuitAndKeepsItsFolderWhileItRuns(staysOpen: Bool) async throws {
    let desk = self.desk(faults: staysOpen ? [.blocksTheList, .staysOpen] : [.blocksTheList])
    let (result, seen) = try await run(.cost, after: [.editor], on: desk)
    #expect(result == "failed")
    #expect(seen.contains("The row stopped"))
    #expect(desk.launches.count == 1)
    #expect(desk.acted == [1])
    #expect(desk.running == (staysOpen ? [1] : []))
    #expect(try folder.text("results.md").contains("left open") == staysOpen)
  }

  @Test(arguments: windowRows)
  func anAppThatTheGuardDoesNotTakeIsNotReadButAskedToQuit(row: ProofRow) async throws {
    let desk = self.desk(faults: [.isMissingInTheGuard])
    let (result, _) = try await run(row, on: desk)
    #expect(result == "failed")
    #expect(desk.read.isEmpty)
    #expect(desk.started > 0)
    #expect(desk.running.isEmpty)
  }

  @Test func aFolderOutsideThePlaceOfTheProofIsNeverRemoved() async throws {
    try PrivateFile.write(Data("Kept".utf8), to: "\(folder.path)/other/kept.txt")
    let entry = #"{"app":"textedit","processID":77,"startTime":2,"folder":"\#(folder.path)/other"}"#
    try folder.write("[\(entry)]", to: "started-apps.json")
    _ = try await run(.terminal, on: desk())
    #expect(try folder.text("other/kept.txt") == "Kept")
  }

  @Test func anAppThatTakesItsTimeToQuitIsWaitedFor() async throws {
    let desk = self.desk(faults: [.quitsSlowly])
    let (result, _) = try await run(.editor, on: desk)
    #expect(result == "passed")
    #expect(desk.running.isEmpty)
  }

  @Test(arguments: windowRows) func aRunThatIsStoppedCleansUpAndSaysSo(row: ProofRow) async throws {
    let desk = self.desk(faults: [.quitsSlowly])
    let running = Task { try await run(row, on: desk, minutes: 120) }
    while desk.started == 0 { try await Task.sleep(for: .microseconds(100)) }
    running.cancel()
    let (result, seen) = try await running.value
    #expect(result == "failed")
    #expect(seen == "The run was stopped")
    #expect(desk.running.isEmpty)
  }

  @Test(arguments: windowRows)
  func anAppThatDoesNotStartFails(row: ProofRow) async throws {
    let (result, seen) = try await run(row, on: desk(faults: [.startsNothing]))
    #expect(result == "failed")
    #expect(seen.contains("Sample refusal"))
    #expect(seen.contains("It may still be open; close it yourself"))
  }

  @Test(arguments: windowRows)
  func anAppThatRanBeforeIsNeitherReadNorEnded(row: ProofRow) async throws {
    let desk = self.desk(faults: [.givesTheOwnersApp])
    let (result, seen) = try await run(row, on: desk)
    #expect(result == "failed")
    #expect(seen.contains("ran before"))
    #expect(seen.contains("Windows named as the proof's may be open in it; close them"))
    #expect(desk.acted.isEmpty)
    #expect(try !folder.entries().contains("started-apps.json"))
  }

  @Test func whileAnotherAppIsInFrontOnlySkippedLinesAreKept() async throws {
    let desk = self.desk(faults: [.ownerComesInFront])
    let (result, _) = try await run(.editor, on: desk)
    #expect(result == "failed")
    #expect(desk.read.isEmpty)
    let kept = try recording("3-vscode")
    #expect(!kept.isEmpty)
    #expect(kept.allSatisfy { $0.content == .skipped })
  }

  @Test(
    arguments: [
      (.frontWindow, .tellsNothing, "only seen by looking"), (.editor, .namesNoDocument, "no document"),
      (.editor, .namesNoKind, "kind"), (.cost, .tellsNothing, "No change"),
    ] as [(ProofRow, FakeDesk.Fault, String)])
  func whatIsMissingFailsTheRowAndIsNamed(row: ProofRow, fault: FakeDesk.Fault, words: String) async throws {
    let (result, seen) = try await run(row, on: desk(faults: [fault]))
    #expect(result == "failed")
    #expect(seen.contains(words), "\(seen)")
  }

  @Test func aRowThatIsNoValidObservationFails() async throws {
    let (result, seen) = try await run(.editor, on: desk(startingAt: -10_000_000))
    #expect(result == "failed")
    #expect(seen.contains("timeOutOfRange"))
  }

  @Test func listeningThatCostsTooMuchFails() async throws {
    let (result, seen) = try await run(.cost, on: desk(load: 0.006))
    #expect(result == "failed")
    #expect(seen.contains("0.60%"))
  }
}
