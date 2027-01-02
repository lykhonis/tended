import Foundation
import Testing
import TrackerTestSupport

@testable import TrackerWindowProof

@Suite struct StartedAppsTests {
  private let folder: TemporaryFolder
  private let place: String
  private let list: ProofFolder
  private let startedApps: StartedApps

  init() throws {
    folder = try TemporaryFolder(prefix: "started-apps")
    place = "\(folder.path)/place"
    list = ProofFolder(path: "\(folder.path)/output")
    startedApps = StartedApps(list: list, processes: FakeProcesses([1: 100]).table, invented: place)
  }

  private func running(_ folder: String) -> StartedApp {
    StartedApp(app: .textEdit, processID: 1, startTime: 100, folder: folder)
  }

  private func ended(_ folder: String) -> StartedApp {
    StartedApp(app: .vsCode, processID: 2, startTime: 100, folder: folder)
  }

  private func write(_ path: String) throws { try PrivateFile.write(Data("Kept".utf8), to: path) }

  @Test(arguments: [
    "/./abc", "/abc/", "//abc", "/abc/.", "/abc/inner", "/abc/inner/..", "/other/../abc", "/abc\0", "/abc/\u{301}", "/",
    "/.", "/..", "", "/../place", "/../output",
  ])
  func aFolderInAnyOtherFormIsIgnored(ending: String) throws {
    try write("\(place)/abc/inner/kept.txt")
    try write("\(place)/other/kept.txt")
    try list.remember(startedApps: [running("\(place)/abc"), ended(place + ending)])
    #expect(try startedApps.removeUnusedFolders() == [running("\(place)/abc")])
    #expect(try folder.text("place/abc/inner/kept.txt") == "Kept")
    #expect(try folder.text("place/other/kept.txt") == "Kept")
    #expect(try list.startedApps() == [running("\(place)/abc")])
  }

  @Test func aFolderInTheFormOfTheProofIsRemovedOnceItsAppHasEnded() throws {
    try write("\(place)/abc/file.txt")
    try write("\(place)/def/file.txt")
    try list.remember(startedApps: [running("\(place)/abc"), ended("\(place)/def")])
    _ = try startedApps.removeUnusedFolders()
    #expect(try FileManager.default.contentsOfDirectory(atPath: place) == ["abc"])
  }

  @Test func nothingIsRemovedBelowAPlaceThatIsALink() throws {
    try write("\(folder.path)/target/abc/kept.txt")
    try FileManager.default.createSymbolicLink(atPath: place, withDestinationPath: "\(folder.path)/target")
    try list.remember(startedApps: [ended("\(place)/abc")])
    #expect(throws: POSIXError.self) { try startedApps.removeUnusedFolders() }
    #expect(try folder.text("target/abc/kept.txt") == "Kept")
  }

  @Test func withoutThePlaceThereIsNothingToRemove() throws {
    try list.remember(startedApps: [ended("\(place)/abc")])
    #expect(try startedApps.removeUnusedFolders().isEmpty)
    #expect(try list.startedApps().isEmpty)
  }
}
