import Testing
import TrackerCore

@Suite struct RecordingHealthTests {
  private static let inPlace: [PluginHealth] = [.installed, .notAsked, .loading]
  private static let failed = PluginHealth.loadFailed(message: "sample")

  private static func spools(_ folder: SpoolFolderState) -> [SpoolStatus] {
    [0, 1].map { SpoolStatus(folder: folder, liveServerWriters: $0) }
  }

  @Test(
    arguments: [PluginHealth.notInstalled, .foreignFolder, .damaged, .outdated, .notLoaded, failed],
    [SpoolFolderState.ok, .missing, .notWritable].flatMap(spools))
  func aProblemOfThePluginComesFirst(plugin: PluginHealth, spool: SpoolStatus) {
    for wrote in [true, false] {
      #expect(RecordingHealth.state(plugin: plugin, spool: spool, wroteSinceAsked: wrote) == .plugin(plugin))
    }
  }

  @Test(arguments: inPlace, [SpoolFolderState.missing, .notWritable].flatMap(spools))
  func aProblemOfTheSpoolFolderComesNext(plugin: PluginHealth, spool: SpoolStatus) {
    for wrote in [true, false] {
      #expect(
        RecordingHealth.state(plugin: plugin, spool: spool, wroteSinceAsked: wrote) == .spoolFolder(spool.folder))
    }
  }

  @Test(arguments: inPlace)
  func aLiveServerWriterRecords(plugin: PluginHealth) {
    for (writers, wrote) in [(1, true), (3, true), (1, false)] {
      let spool = SpoolStatus(folder: .ok, liveServerWriters: writers)
      #expect(RecordingHealth.state(plugin: plugin, spool: spool, wroteSinceAsked: wrote) == .recording)
    }
  }

  @Test(
    arguments: [
      // opencode lists the plugin as active, and no writer appeared.
      (.installed, false, .notWriting),
      (.installed, true, .ready), (.notAsked, false, .ready), (.notAsked, true, .ready), (.loading, false, .ready),
      (.loading, true, .ready),
    ] as [(PluginHealth, Bool, RecordingState)])
  func withoutALiveWriterOnlyALoadedPluginThatNeverWroteIsAFault(
    plugin: PluginHealth, wroteSinceAsked: Bool, state: RecordingState
  ) {
    let spool = SpoolStatus(folder: .ok, liveServerWriters: 0)
    #expect(RecordingHealth.state(plugin: plugin, spool: spool, wroteSinceAsked: wroteSinceAsked) == state)
  }

  @Test(arguments: [PluginHealth.installed, failed])
  func anAnswerHoldsAsLongAsTheProcessThatGaveIt(plugin: PluginHealth) {
    func asksAgain(_ asked: OpencodeProcess, _ current: OpencodeProcess) -> Bool {
      RecordingHealth.asksAgain(plugin: plugin, asked: asked, current: current)
    }
    #expect(!asksAgain(.running(7), .running(7)))
    #expect(asksAgain(.running(7), .running(8)))
    #expect(asksAgain(.running(7), .none))
    #expect(asksAgain(.none, .running(7)))
    #expect(asksAgain(.running(7), .unknown) && asksAgain(.unknown, .unknown))
  }

  @Test(arguments: [OpencodeProcess.running(7), .none, .unknown])
  func opencodeThatWasNotAskedIsAskedUnlessNoneRuns(asked: OpencodeProcess) {
    for current in [OpencodeProcess.running(7), .running(8), .unknown] {
      #expect(RecordingHealth.asksAgain(plugin: .notAsked, asked: asked, current: current))
    }
    #expect(!RecordingHealth.asksAgain(plugin: .notAsked, asked: asked, current: .none))
  }

  @Test func whatDoesNotLastIsAskedAgainAndWhatTheFolderTellsIsNot() {
    for current in [OpencodeProcess.running(7), .running(8), .none, .unknown] {
      for plugin in [PluginHealth.notLoaded, .loading] {
        #expect(RecordingHealth.asksAgain(plugin: plugin, asked: .running(7), current: current))
      }
      for plugin in [PluginHealth.notInstalled, .foreignFolder, .damaged, .outdated] {
        #expect(!RecordingHealth.asksAgain(plugin: plugin, asked: .running(7), current: current))
      }
    }
  }
}
