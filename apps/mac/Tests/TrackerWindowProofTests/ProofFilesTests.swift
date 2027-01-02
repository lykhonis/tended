import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@testable import TrackerWindowProof

@Suite struct ProofFilesTests {
  private let folder: TemporaryFolder
  private let files: ProofFiles

  init() throws {
    folder = try TemporaryFolder(prefix: "proof-files")
    files = ProofFiles(path: "\(folder.path)/invented")
  }

  @Test func whatIsMadeIsRemoved() throws {
    try files.make()
    for file in [files.firstText, files.secondText, files.otherText, files.projectFile, files.secondProjectFile] {
      #expect(FileManager.default.fileExists(atPath: file))
      #expect(URL(filePath: file).lastPathComponent.contains("Tended proof"))
    }
    let mode = try FileManager.default.attributesOfItem(atPath: files.path)[.posixPermissions] as? Int
    #expect(mode == 0o700)
    try files.remove()
    #expect(try folder.entries().isEmpty)
    try files.remove()
  }

  @Test func aRenamedTextIsMoved() throws {
    try files.make()
    let renamed = try files.rename(files.firstText)
    #expect(!FileManager.default.fileExists(atPath: files.firstText))
    #expect(FileManager.default.fileExists(atPath: renamed))
  }

  @Test func onlyTheOwnerReadsWhatIsMade() throws {
    try files.make()
    _ = try files.editor([files.project])
    for path in try FileManager.default.subpathsOfDirectory(atPath: files.path) {
      let attributes = try FileManager.default.attributesOfItem(atPath: "\(files.path)/\(path)")
      let isFolder = attributes[.type] as? FileAttributeType == .typeDirectory
      #expect(attributes[.posixPermissions] as? Int == (isFolder ? 0o700 : 0o600))
    }
  }

  @Test func theEditorKeepsWhatItStoresInTheFolderOfTheProof() throws {
    try files.make()
    let launch = try files.editor([files.project, files.projectFile])
    let place = "\(files.path)/code-1"
    #expect(launch.app == .vsCode)
    #expect(launch.documents.isEmpty)
    #expect(launch.environment == ["VSCODE_PORTABLE": place])
    #expect(
      launch.arguments == [
        "--user-data-dir", "\(place)/user-data", "--extensions-dir", "\(place)/extensions", "--shared-data-dir",
        "\(place)/shared-data", "--skip-add-to-recently-opened", "--disable-workspace-trust", "--skip-welcome",
        "--skip-release-notes", "--disable-telemetry", "--disable-updates", "--use-inmemory-secretstorage",
        "--new-window", files.project,
        files.projectFile,
      ])
    let settings = try folder.text("invented/code-1/user-data/User/settings.json")
    #expect(settings.contains(#""window.restoreWindows":"none""#))
    #expect(settings.contains(#""files.hotExit":"off""#))
    #expect(try files.editor([files.project]).environment == ["VSCODE_PORTABLE": "\(files.path)/code-2"])
  }

  @Test func theTextEditorIsStartedWithoutTheWindowsOfBefore() throws {
    try files.make()
    let launch = files.text([files.firstText])
    #expect(launch.arguments == ["-ApplePersistenceIgnoreState", "YES"])
    #expect(launch.documents == [files.firstText])
    #expect(launch.environment.isEmpty)
  }

  private func isOwn(_ title: String, of launch: AppLaunch) -> Bool {
    launch.windows.judge(
      WindowReading(
        app: nil, appName: nil, webAddressApps: [], declaresWebAddresses: false, manifestParent: nil,
        startAddress: nil, title: title, document: nil, documentKind: nil, tab: nil)) == .own
  }

  @Test(arguments: [
    ("Tended proof one.txt", true), ("Tended proof one", true), ("Tended proof renamed.txt", true),
    ("Tended proof other.txt", false), ("Tended proof", false), ("Tended proof one.txt — Tended proof one", false),
    ("Untitled", false), ("Private diary", false),
  ])
  func aTextIsTitledWithTheNameOfItsFile(title: String, isExpected: Bool) {
    #expect(isOwn(title, of: files.text([files.firstText])) == isExpected)
  }

  @Test(arguments: [
    ("Tended proof second notes.txt — Tended proof (Workspace)", true), ("Tended proof (Workspace)", true),
    ("Visual Studio Code", true), ("Tended proof notes.txt — Tended proof (Workspace)", false),
    ("diary.txt — Tended proof (Workspace)", false), ("Tended proof second notes.txt — Private", false),
    ("Welcome", false),
  ])
  func aWindowOfTheEditorIsTitledWithWhatItWasGiven(title: String, isExpected: Bool) throws {
    try files.make()
    #expect(try isOwn(title, of: files.editor([files.workspace, files.secondProjectFile])) == isExpected)
  }

  @Test func chromeKeepsItsProfileInTheFolderOfTheProofAndOpensNoWayIntoIt() throws {
    try files.make()
    let launch = try files.chrome()
    let profile = "\(files.path)/chrome-1/profile"
    #expect(launch.app == .chrome)
    #expect(launch.documents.isEmpty && launch.environment.isEmpty)
    #expect(launch.profile == profile)
    #expect(
      launch.arguments == [
        "--user-data-dir=\(profile)", "--use-mock-keychain", "--no-first-run", "--no-default-browser-check",
        "--disable-search-engine-choice-screen", "--hide-crash-restore-bubble", "--disable-sync",
        "--disable-default-apps", "--disable-extensions", "--disable-component-update",
        "--disable-background-networking", "--metrics-recording-only", "--disable-breakpad",
        "--disable-domain-reliability", "--no-pings", "--new-window", "http://allowed.localhost:47613/start",
      ])
    for refused in ["--remote-debugging", "--enable-automation", "--load-extension"] {
      #expect(!launch.arguments.contains { $0.hasPrefix(refused) })
    }
    let mode = try FileManager.default.attributesOfItem(atPath: profile)[.posixPermissions] as? Int
    #expect(mode == 0o700)
    #expect(try files.chrome().profile == "\(files.path)/chrome-2/profile")
    #expect(try files.editor([files.project]).profile == nil)
  }
}
