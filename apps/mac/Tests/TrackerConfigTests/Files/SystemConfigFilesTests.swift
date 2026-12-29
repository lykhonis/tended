import Foundation
import Synchronization
import System
import Testing

@testable import TrackerConfig

@Suite struct SystemConfigFilesTests {
  private let root: TemporaryFolder
  private let files: SystemConfigFiles

  init() throws {
    root = try TemporaryFolder()
    files = SystemConfigFiles(folder: "\(root.path)/home/example", applicationSupport: "\(root.path)/support")
  }

  private func write(_ text: String, _ file: ConfigFile = .config) throws -> Bool {
    try files.replace(file, with: Data(text.utf8), ifStill: nil)
  }

  private func content(_ text: String) -> ConfigFileContent { .text(Data(text.utf8)) }

  @Test func theFourFilesAreInTheFolder() {
    #expect(files.paths.config == "\(root.path)/home/example/config.yaml")
    #expect(files.paths.schema == "\(root.path)/home/example/config.schema.json")
    #expect(files.paths.status == "\(root.path)/home/example/status.yaml")
    #expect(files.paths.guide == "\(root.path)/home/example/README.md")
  }

  @Test func theFolderAndTheFilesAreForTheOwnerOnly() throws {
    #expect(files.read(.config) == .missing)
    try files.prepareFolder()
    #expect(try root.mode("home/example") == S_IFDIR | 0o700)
    for file in ConfigFile.allCases {
      #expect(try write("a", file))
      #expect(try root.mode("home/example/\(file.rawValue)") == S_IFREG | 0o600)
      #expect(files.read(file) == content("a"))
    }
    #expect(try root.entries("home/example") == Set(ConfigFile.allCases.map(\.rawValue)))
  }

  @Test func anOpenFolderIsClosedAndAnOpenFileReplaced() throws {
    try FileManager.default.createDirectory(atPath: "\(root.path)/home/example", withIntermediateDirectories: true)
    chmod("\(root.path)/home/example", 0o755)
    try root.write("old", to: "home/example/config.yaml")
    chmod("\(root.path)/home/example/config.yaml", 0o644)
    try files.prepareFolder()
    #expect(try root.mode("home/example") == S_IFDIR | 0o700)
    #expect(files.read(.config) == content("old"))
    #expect(try write("new"))
    #expect(try root.mode("home/example/config.yaml") == S_IFREG | 0o600)
  }

  /// Who has the old file open still reads all of it, so nobody ever sees a part of the new one.
  @Test(arguments: ConfigFile.allCases)
  func aNewFileTakesThePlaceOfTheOldOne(file: ConfigFile) throws {
    #expect(try write("old", file))
    let old = try FileHandle(forReadingFrom: URL(filePath: "\(root.path)/home/example/\(file.rawValue)"))
    #expect(try write("the new text", file))
    #expect(try old.readToEnd() == Data("old".utf8))
    #expect(files.read(file) == content("the new text"))
    #expect(try root.entries("home/example") == [file.rawValue])
  }

  @Test(arguments: ConfigFile.allCases)
  func aWriteThatFailsLeavesTheOldFileWhole(file: ConfigFile) throws {
    #expect(try write("old", file))
    chmod("\(root.path)/home/example", 0o500)
    #expect(throws: Errno.permissionDenied) { try write("new", file) }
    chmod("\(root.path)/home/example", 0o700)
    #expect(files.read(file) == content("old"))
    #expect(try root.entries("home/example") == [file.rawValue])
  }

  @Test func aFolderInThePlaceOfTheFileStays() throws {
    try files.prepareFolder()
    try FileManager.default.createDirectory(
      atPath: "\(root.path)/home/example/config.yaml/inside", withIntermediateDirectories: true)
    #expect(reason(files.read(.config)) == .notAFile)
    #expect(throws: Errno.isDirectory) { try write("new") }
    #expect(try root.entries("home/example") == ["config.yaml"])
    #expect(try root.entries("home/example/config.yaml") == ["inside"])
  }

  @Test func aFileThatIsNotTheExpectedOneIsLeftAlone() throws {
    #expect(try write("newer"))
    #expect(try !files.replace(.config, with: Data("app".utf8), ifStill: content("older")))
    #expect(try !files.replace(.config, with: Data("app".utf8), ifStill: .missing))
    #expect(files.read(.config) == content("newer"))
    #expect(try root.entries("home/example") == ["config.yaml"])
    #expect(try files.replace(.config, with: Data("app".utf8), ifStill: content("newer")))
    #expect(files.read(.config) == content("app"))
  }

  @Test func aMissingFileIsWrittenOnlyWhenItIsStillMissing() throws {
    #expect(try !files.replace(.config, with: Data("app".utf8), ifStill: content("older")))
    #expect(files.read(.config) == .missing)
    #expect(try files.replace(.config, with: Data("app".utf8), ifStill: .missing))
    #expect(files.read(.config) == content("app"))
  }

  @Test func aLinkIsReadAndReplacedAndItsTargetStays() throws {
    try files.prepareFolder()
    try root.write("outside", to: "real.yaml")
    symlink("\(root.path)/real.yaml", "\(root.path)/home/example/config.yaml")
    #expect(files.read(.config) == .text(Data("outside".utf8), isLinked: true))
    #expect(try files.replace(.config, with: Data("app".utf8), ifStill: files.read(.config)))
    #expect(try root.mode("home/example/config.yaml") == S_IFREG | 0o600)
    #expect(files.read(.config) == content("app"))
    #expect(try root.text("real.yaml") == "outside")
  }

  private func reason(_ content: ConfigFileContent) -> UnreadableFile? {
    guard case .unreadable(let reason, _) = content else { return nil }
    return reason
  }

  @Test func whatIsNoReadableFileHasAReason() throws {
    try files.prepareFolder()
    let path = "\(root.path)/home/example/config.yaml"
    symlink("\(root.path)/nothing", path)
    #expect(reason(files.read(.config)) == .brokenLink)
    unlink(path)
    symlink("config.yaml", path)
    #expect(reason(files.read(.config)) == .system(.tooManySymbolicLinkLevels))
    unlink(path)
    mkfifo(path, 0o600)
    #expect(reason(files.read(.config)) == .notAFile)
    unlink(path)
    #expect(try write("a"))
    chmod(path, 0)
    #expect(reason(files.read(.config)) == .system(.permissionDenied))
    chmod(path, 0o600)
    truncate(path, 4 * 1_024 * 1_024)
    #expect(files.read(.config) == .text(Data("a".utf8) + Data(count: 4 * 1_024 * 1_024 - 1)))
    truncate(path, 1 << 40)
    #expect(reason(files.read(.config)) == .tooLarge)
  }

  /// Nobody knows what is in them, so a choice of the owner for one must not count for the other.
  @Test func filesThatCannotBeReadAreToldApart() throws {
    try files.prepareFolder()
    let path = "\(root.path)/home/example/config.yaml"
    let most: off_t = 4 * 1_024 * 1_024
    var seen: [ConfigFileContent] = []
    func see() {
      let content = files.read(.config)
      #expect(!seen.contains(content))
      #expect(files.read(.config) == content)
      seen.append(content)
    }
    func make(size: off_t, modified: Double) throws {
      truncate(path, size)
      try FileManager.default.setAttributes(
        [.modificationDate: Date(timeIntervalSince1970: modified)], ofItemAtPath: path)
    }
    #expect(try write("a"))
    try make(size: most + 1, modified: 1)
    see()
    try make(size: most + 2, modified: 1)
    see()
    try make(size: most + 2, modified: 2)
    see()
    try make(size: most + 2, modified: 2.5)
    see()
    // Another file with the same size and time. The first one stays, so that its number is not given again.
    rename(path, path + "~")
    #expect(try write("a"))
    try make(size: most + 2, modified: 2.5)
    see()
    chmod(path, 0)
    see()
    unlink(path)
    symlink("\(root.path)/nothing", path)
    see()
    unlink(path)
    symlink("\(root.path)/nothing else", path)
    see()
    #expect(try !files.replace(.config, with: Data("app".utf8), ifStill: seen[0]))
    #expect(try files.replace(.config, with: Data("app".utf8), ifStill: seen.last))
  }

  /// Closing a file of the database takes away the locks that the app holds on it, so it must not even be opened.
  @Test func aLinkToTheDataOfTheAppOrToADeviceIsNotOpened() throws {
    try files.prepareFolder()
    for folder in ["support/spool", "Other"] {
      try FileManager.default.createDirectory(atPath: "\(root.path)/\(folder)", withIntermediateDirectories: true)
    }
    for name in ["support/data", "support/spool/a", "Other/a", "supporting"] { try root.write("a", to: name) }
    symlink("\(root.path)/support", "\(root.path)/Other/folder")
    symlink("\(root.path)/Other/folder/data", "\(root.path)/Other/file")
    symlink("file", "\(root.path)/Other/again")
    symlink("/dev/fd", "\(root.path)/Other/devices")
    let path = "\(root.path)/home/example/config.yaml"
    mkfifo("\(root.path)/support/pipe", 0o600)
    for target in [
      "support/data", "support/spool/a", "Other/folder/data", "Other/file", "Other/again", "support", "support/pipe",
      "SUPPORT/data", "Other/devices/0",
    ] {
      unlink(path)
      symlink("\(root.path)/\(target)", path)
      if access(path, F_OK) != 0 { continue }
      #expect(reason(files.read(.config)) == .refusedLink, "\(target)")
    }
    for target in ["/dev/null", "/dev/zero", "/dev/fd/0", "../../support/data"] {
      unlink(path)
      symlink(target, path)
      #expect(reason(files.read(.config)) == .refusedLink, "\(target)")
    }
    // The content of the target may change all the time, and the link is still the same.
    let content = files.read(.config)
    try root.write("more", to: "support/data")
    #expect(files.read(.config) == content)
    #expect(try files.replace(.config, with: Data("app".utf8), ifStill: content))
    #expect(try root.text("support/data") == "more")
    for target in ["Other/a", "supporting"] {
      unlink(path)
      symlink("\(root.path)/\(target)", path)
      #expect(files.read(.config) == .text(Data("a".utf8), isLinked: true), "\(target)")
    }
  }

  /// A missing file would be written again, and the link would be gone.
  @Test func aLinkWhoseTargetGoesAwayIsNeverMissing() throws {
    try files.prepareFolder()
    try root.write("a", to: "real.yaml")
    let (target, away) = ("\(root.path)/real.yaml", "\(root.path)/away.yaml")
    symlink(target, "\(root.path)/home/example/config.yaml")
    let isDone = Mutex(false)
    let toggler = Thread {
      while !isDone.withLock({ $0 }) {
        rename(target, away)
        rename(away, target)
      }
    }
    toggler.start()
    defer { isDone.withLock { $0 = true } }
    for _ in 0..<20_000 { try #require(files.read(.config) != .missing) }
  }

  @Test func aLinkIsReadBeforeTheAppHasAnyData() throws {
    try files.prepareFolder()
    try root.write("a", to: "real.yaml")
    symlink("\(root.path)/real.yaml", "\(root.path)/home/example/config.yaml")
    #expect(files.read(.config) == .text(Data("a".utf8), isLinked: true))
  }

  /// Such a list comes from a folder further up, and gives access whatever the permissions say.
  @Test func anAccessListIsCleared() throws {
    try FileManager.default.createDirectory(atPath: "\(root.path)/home/example", withIntermediateDirectories: true)
    try root.write("old", to: "home/example/config.yaml")
    let inherited = "everyone allow read,search,file_inherit,directory_inherit"
    try root.addAccess(inherited, to: "home/example")
    #expect(root.hasAccessList("home/example"))
    _ = try files.replace(.config, with: Data("new".utf8), ifStill: nil)
    #expect(!root.hasAccessList("home/example"))
    #expect(!root.hasAccessList("home/example/config.yaml"))
    try root.addAccess(inherited, to: "home/example")
    try files.prepareFolder()
    #expect(!root.hasAccessList("home/example"))

    try FileManager.default.removeItem(atPath: "\(root.path)/home/example")
    try root.addAccess(inherited, to: "home")
    for file in ConfigFile.allCases {
      #expect(try write("a", file))
      #expect(!root.hasAccessList("home/example/\(file.rawValue)"))
    }
    #expect(!root.hasAccessList("home/example"))
    #expect(root.hasAccessList("home"), "a folder further up is not the app's")
  }

  /// What an app that ended in the middle of a write left, and a link in its place that leads out of the folder.
  @Test func whatIsInThePlaceOfTheTemporaryFileIsNotFollowed() throws {
    #expect(try write("old"))
    try root.write("outside", to: "real.yaml")
    let temporary = "\(root.path)/home/example/\(SystemConfigFiles.temporaryName(of: .config))"
    symlink("\(root.path)/real.yaml", temporary)
    #expect(try write("new"))
    #expect(files.read(.config) == content("new"))
    #expect(try root.text("real.yaml") == "outside")
    try root.write("left", to: "home/example/\(SystemConfigFiles.temporaryName(of: .config))")
    #expect(try write("newer"))
    #expect(try root.entries("home/example") == ["config.yaml"])
  }

  @Test func aLinkInThePlaceOfTheFolderIsRefused() throws {
    try FileManager.default.createDirectory(atPath: "\(root.path)/elsewhere", withIntermediateDirectories: true)
    try root.write("outside", to: "elsewhere/config.yaml")
    try FileManager.default.createDirectory(atPath: "\(root.path)/home", withIntermediateDirectories: true)
    symlink("\(root.path)/elsewhere", "\(root.path)/home/example")
    let mode = try root.mode("elsewhere")
    let error = ConfigFolderError.notAFolder(path: "\(root.path)/home/example")
    #expect(throws: error) { try files.prepareFolder() }
    #expect(throws: error) { try write("app") }
    #expect(files.read(.config) == .unreadable(.folder))
    #expect(try root.entries("elsewhere") == ["config.yaml"])
    #expect(try root.text("elsewhere/config.yaml") == "outside")
    #expect(try root.mode("elsewhere") == mode)
  }

  @Test func aFileInThePlaceOfTheFolderIsRefused() throws {
    try FileManager.default.createDirectory(atPath: "\(root.path)/home", withIntermediateDirectories: true)
    try root.write("a", to: "home/example")
    let error = ConfigFolderError.notAFolder(path: "\(root.path)/home/example")
    #expect(throws: error) { try files.prepareFolder() }
    #expect(files.read(.config) == .unreadable(.folder))
    #expect(try root.text("home/example") == "a")
  }

  @Test func aFolderOfAnotherUserIsRefused() throws {
    let other = SystemConfigFiles(folder: "/usr", applicationSupport: "\(root.path)/support")
    #expect(throws: ConfigFolderError.otherOwner(path: "/usr")) { try other.prepareFolder() }
    #expect(other.read(.config) == .unreadable(.folder))
  }

  /// A link further up is the owner's way to their home folder or to all of their settings.
  @Test func aLinkAboveTheFolderIsFollowed() throws {
    try FileManager.default.createDirectory(atPath: "\(root.path)/elsewhere", withIntermediateDirectories: true)
    symlink("\(root.path)/elsewhere", "\(root.path)/home")
    #expect(try write("app"))
    #expect(try root.text("elsewhere/example/config.yaml") == "app")
  }

  @Test func aFolderThatIsGoneIsMadeAgain() throws {
    #expect(try write("a"))
    try FileManager.default.removeItem(atPath: "\(root.path)/home")
    #expect(files.read(.config) == .missing)
    #expect(try write("b"))
    #expect(try root.mode("home/example") == S_IFDIR | 0o700)
  }
}
