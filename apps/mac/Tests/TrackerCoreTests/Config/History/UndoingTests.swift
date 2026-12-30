import Testing
import TrackerTestSupport

@testable import TrackerCore

@Suite struct UndoingTests {
  private let a = client("client-a")
  private let b = client("client-b")
  private let idle = GlobalSettings.defaults.with(idleAfterSeconds: 300)

  private func history(undone: Set<Int> = []) -> ConfigHistory {
    ConfigHistory(versions: [
      version(4, document([a]), from: "2026-01-04", undone: undone.contains(4)),
      version(5, document(settings: idle, [a, b]), from: "2026-01-05", undone: undone.contains(5)),
      version(6, document(settings: idle, [b, a]), from: "2026-01-06", undone: undone.contains(6)),
    ])
  }

  private func undone(_ version: ConfigVersion) -> ConfigVersion {
    ConfigVersion(
      version: version.version, document: version.document, origin: version.origin, acceptedAt: version.acceptedAt,
      appliesFrom: version.appliesFrom, undone: true)
  }

  @Test(arguments: 0..<300 as Range<UInt64>)
  func withoutLatestChangeUndoesTheLatestChangeAndEveryVersionAboveIt(seed: UInt64) {
    var random = RandomConfigs(generator: SeededGenerator(seed: seed))
    let versions = random.versions()
    let history = ConfigHistory(versions: versions)
    let expected =
      history.latestChange.map { latest in
        ConfigHistory(versions: versions.map { $0.version >= latest.version.version ? undone($0) : $0 })
      } ?? history
    #expect(history.withoutLatestChange() == expected)
  }

  @Test func undoingFromTheChangeUndoesItAndEveryVersionAboveIt() {
    #expect(history().latestChange?.version.version == 5)
    #expect(history().undoing(from: 5) == history(undone: [5, 6]))
    #expect(history().undoing(from: 5).inForce?.version == 4)
  }

  @Test func undoingFromTheLastVersionUndoesOnlyIt() {
    #expect(history().undoing(from: 6) == history(undone: [6]))
  }

  @Test func aVersionAboveTheChangeThatWasUndoneStaysUndone() {
    #expect(history(undone: [6]).undoing(from: 5) == history(undone: [5, 6]))
    #expect(history(undone: [5]).undoing(from: 5) == history(undone: [5, 6]))
  }

  @Test func anUndoTakesTheVersionAndThoseAboveItThatAreNotUndone() {
    #expect(history().versionsToUndo(from: 5) == [5, 6])
    #expect(history().versionsToUndo(from: 6) == [6])
    #expect(history(undone: [4, 5]).versionsToUndo(from: 4) == [6])
    #expect(history().versionsToUndo(from: 7).isEmpty)
  }
}
