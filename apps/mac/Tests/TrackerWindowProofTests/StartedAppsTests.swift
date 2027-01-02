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
    try startedApps.removeUnusedFolders()
    #expect(try startedApps.leftovers().map(\.folder) == ["\(place)/abc"])
    #expect(try folder.text("place/abc/inner/kept.txt") == "Kept")
    #expect(try folder.text("place/other/kept.txt") == "Kept")
    #expect(try list.startedApps() == [running("\(place)/abc")])
  }

  @Test func aFolderInTheFormOfTheProofIsRemovedOnceItsAppHasEnded() throws {
    try write("\(place)/abc/file.txt")
    try write("\(place)/def/file.txt")
    try list.remember(startedApps: [running("\(place)/abc"), ended("\(place)/def")])
    try startedApps.removeUnusedFolders()
    #expect(try FileManager.default.contentsOfDirectory(atPath: place) == ["abc"])
  }

  @Test func nothingIsRemovedBelowAPlaceThatIsALink() throws {
    try write("\(folder.path)/target/abc/kept.txt")
    try FileManager.default.createSymbolicLink(atPath: place, withDestinationPath: "\(folder.path)/target")
    try list.remember(startedApps: [ended("\(place)/abc")])
    #expect(throws: POSIXError.self) { try startedApps.removeUnusedFolders() }
    #expect(try folder.text("target/abc/kept.txt") == "Kept")
  }

  @Test func aFolderIsInTheListBeforeItsRemovalIsTried() throws {
    let row = "\(place)/abc"
    try write("\(row)/kept/file.txt")
    chmod("\(row)/kept", 0o500)
    try startedApps.removeUnusedFolders(and: row)
    #expect(try list.heldFolders() == [row])
    try write("\(place)/def/file.txt")
    try list.remember(startedApps: [ended("\(place)/def")])
    try startedApps.removeUnusedFolders()
    #expect(!FileManager.default.fileExists(atPath: "\(place)/def"))
    #expect(try startedApps.leftovers().map(\.folder) == [row])

    chmod("\(row)/kept", 0o700)
    try startedApps.removeUnusedFolders()
    #expect(try startedApps.leftovers().isEmpty)
    #expect(!FileManager.default.fileExists(atPath: place))
  }

  @Test func withoutThePlaceThereIsNothingToRemove() throws {
    try list.remember(startedApps: [ended("\(place)/abc")])
    try startedApps.removeUnusedFolders()
    #expect(try startedApps.leftovers().isEmpty)
    #expect(try list.startedApps().isEmpty)
  }

  private func lock(_ row: String, to target: String) throws {
    let profile = "\(place)/\(row)/chrome-1/profile"
    try PrivateFile.makeFolder(profile)
    try FileManager.default.createSymbolicLink(atPath: "\(profile)/SingletonLock", withDestinationPath: target)
  }

  @Test func aFolderStaysWhileTheLockOfAProfileInItNamesALivingProcess() throws {
    let processes = FakeProcesses([9: 50])
    let startedApps = StartedApps(list: list, processes: processes.table, invented: place)
    try lock("abc", to: "sample-host.local-9")
    try list.remember(startedApps: [ended("\(place)/abc")])
    try startedApps.removeUnusedFolders()
    #expect(try startedApps.leftovers().map(\.isInUse) == [true])
    #expect(FileManager.default.fileExists(atPath: "\(place)/abc/chrome-1/profile"))

    processes.end(9)
    try startedApps.removeUnusedFolders()
    #expect(try startedApps.leftovers().isEmpty)
    #expect(!FileManager.default.fileExists(atPath: place))
  }

  @Test(arguments: ["sample-host-8", "sample-host", "sample-host-", "sample-host-x", "-0", "1/2"])
  func aLockThatNamesNoLivingProcessKeepsNothing(target: String) throws {
    try lock("abc", to: target)
    try list.remember(startedApps: [ended("\(place)/abc")])
    try startedApps.removeUnusedFolders()
    #expect(try startedApps.leftovers().isEmpty)
    #expect(!FileManager.default.fileExists(atPath: place))
  }

  @Test func theLockNamesTheProcessAfterTheLastDash() throws {
    try lock("abc", to: "sample-host-7-41")
    #expect(try ProfileLock.processID(in: "\(place)/abc/chrome-1/profile") == 41)
    #expect(try ProfileLock.processID(in: "\(place)/abc") == nil)
  }
}
