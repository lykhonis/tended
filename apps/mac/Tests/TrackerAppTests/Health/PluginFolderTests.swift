import Testing
import TrackerCore

@testable import TrackerApp

/// The folder of the plugin changes while the same opencode runs.
@MainActor @Suite struct PluginFolderTests {
  private static let idle = SpoolStatus(folder: .ok, liveServerWriters: 0)
  private static let writing = SpoolStatus(folder: .ok, liveServerWriters: 1)

  @Test(
    arguments: [PluginHealth.notInstalled, .damaged, .outdated, .foreignFolder], [PluginHealth.installed, .notAsked])
  func aProblemOfTheFolderShowsWithinAMinute(problem: PluginHealth, before: PluginHealth) async {
    let bench = HealthBench(state: before, spool: Self.idle)
    if before == .notAsked { bench.opencode.value = .success(nil) } else { bench.spool.value = Self.writing }
    await bench.whileFollowing {
      await bench.model.check()
      bench.spool.value = Self.idle
      await bench.model.refresh()
      for _ in 1...60 { await bench.minute() }
      #expect(bench.model.status == .known(.ready))
      #expect(bench.installer.calls == [.check])
      #expect(bench.installer.looks.value == 60)

      bench.installer.set { $0.check = .success(problem) }
      for _ in 1...60 { await bench.minute() }
      #expect(bench.model.status == .known(.plugin(problem)))
      #expect(bench.installer.calls.filter { $0 == .check }.count == 2)
    }
  }

  @Test func aFolderThatIsWholeAgainIsCheckedAgain() async {
    let bench = HealthBench(state: .damaged)
    await bench.whileFollowing {
      await bench.model.check()
      bench.installer.set { $0.check = .success(.installed) }
      await bench.minute()
      #expect(bench.model.status == .known(.recording))
      #expect(bench.installer.calls == [.check, .check])
    }
  }

  @Test func aChangeOfTheFolderDoesNotWaitForTheRareChecks() async {
    let bench = HealthBench(state: .notLoaded)
    await bench.whileFollowing {
      await bench.model.check()
      for _ in 1...20 { await bench.minute() }
      bench.installer.set { $0.check = .success(.notInstalled) }
      await bench.minute()
      #expect(bench.model.status == .known(.plugin(.notInstalled)))
    }
  }

  @Test func aFolderThatCannotBeLookedAtIsCheckedWhichTellsWhy() async {
    let bench = HealthBench(state: .installed)
    await bench.whileFollowing {
      await bench.model.check()
      bench.installer.set {
        $0.look = .failure(SampleError("not readable"))
        $0.check = .failure(SampleError("not readable"))
      }
      await bench.minute()
      #expect(bench.model.status == .unknown)
      #expect(bench.model.summary?.detail?.technical == "not readable")
    }
  }
}
