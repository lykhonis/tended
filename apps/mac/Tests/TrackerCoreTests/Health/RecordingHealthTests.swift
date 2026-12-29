import Testing
import TrackerCore

@Suite struct RecordingHealthTests {
  private static let spools = [SpoolFolderState.ok, .missing, .notWritable].flatMap { folder in
    [0, 1].map { SpoolStatus(folder: folder, liveServerWriters: $0) }
  }

  @Test(
    arguments: [
      PluginHealth.notInstalled, .foreignFolder, .damaged, .outdated, .notLoaded, .loadFailed(message: "sample"),
    ], spools)
  func aProblemOfThePluginComesFirst(plugin: PluginHealth, spool: SpoolStatus) {
    #expect(RecordingHealth.state(plugin: plugin, spool: spool) == .plugin(plugin))
  }

  @Test(arguments: [SpoolFolderState.missing, .notWritable], [0, 1])
  func aProblemOfTheSpoolFolderComesNext(folder: SpoolFolderState, writers: Int) {
    let spool = SpoolStatus(folder: folder, liveServerWriters: writers)
    #expect(RecordingHealth.state(plugin: .installed, spool: spool) == .spoolFolder(folder))
  }

  @Test(arguments: [(0, RecordingState.notWriting), (1, .recording), (3, .recording)])
  func aLoadedPluginRecordsWhenAServerWriterIsAlive(writers: Int, state: RecordingState) {
    let spool = SpoolStatus(folder: .ok, liveServerWriters: writers)
    #expect(RecordingHealth.state(plugin: .installed, spool: spool) == state)
  }
}
