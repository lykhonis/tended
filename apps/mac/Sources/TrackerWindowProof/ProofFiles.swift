import Foundation

struct ProofFiles {
  let path: String

  private var texts: String { "\(path)/texts" }
  var firstText: String { "\(texts)/Tended proof one.txt" }
  var secondText: String { "\(texts)/Tended proof two.txt" }
  var otherText: String { "\(texts)/Tended proof other.txt" }
  var project: String { "\(path)/Tended proof project" }
  var projectFile: String { "\(project)/Tended proof notes.txt" }
  private var secondProject: String { "\(path)/Tended proof second" }
  var secondProjectFile: String { "\(secondProject)/Tended proof second notes.txt" }
  var workspace: String { "\(path)/Tended proof.code-workspace" }

  private static let editorSettings: [String: String] = [
    "window.restoreWindows": "none", "workbench.startupEditor": "none", "update.mode": "none",
    "telemetry.telemetryLevel": "off", "files.hotExit": "off",
  ]

  func make() throws {
    for file in [firstText, secondText, otherText, projectFile, secondProjectFile] {
      try PrivateFile.write(Data("Invented\n".utf8), to: file)
    }
    let folders = ["folders": [["path": project], ["path": secondProject]]]
    try PrivateFile.write(JSONEncoder().encode(folders), to: workspace)
  }

  func remove() throws {
    guard FileManager.default.fileExists(atPath: path) else { return }
    try FileManager.default.removeItem(atPath: path)
  }

  private static let renamedText = "Tended proof renamed.txt"

  func rename(_ file: String) throws -> String {
    let source = URL(filePath: file)
    let target = source.deletingLastPathComponent().appending(path: Self.renamedText)
    let coordinator = NSFileCoordinator()
    var refusal: NSError?
    var move: Result<Void, any Error> = .success(())
    coordinator.coordinate(
      writingItemAt: source, options: .forMoving, writingItemAt: target, options: .forReplacing, error: &refusal
    ) { from, to in
      coordinator.item(at: from, willMoveTo: to)
      move = Result { try FileManager.default.moveItem(at: from, to: to) }
      if case .success = move { coordinator.item(at: from, didMoveTo: to) }
    }
    if let refusal { throw refusal }
    try move.get()
    return target.path
  }

  func text(_ files: [String]) -> AppLaunch {
    let names = files.map(Self.name) + [Self.renamedText]
    return AppLaunch(
      app: .textEdit, arguments: ["-ApplePersistenceIgnoreState", "YES"], documents: files, environment: [:],
      windows: InventedWindows(folder: path, names: Set(names + names.map(Self.stem)), form: .oneName))
  }

  func editor(_ opened: [String]) throws -> AppLaunch {
    let place = nextPlace("code-")
    let settings = "\(place)/user-data"
    try PrivateFile.write(JSONEncoder().encode(Self.editorSettings), to: "\(settings)/User/settings.json")
    let names = opened.map { $0 == workspace ? "\(Self.stem(Self.name($0))) (Workspace)" : Self.name($0) }
    return AppLaunch(
      app: .vsCode,
      arguments: [
        "--user-data-dir", settings, "--extensions-dir", "\(place)/extensions", "--shared-data-dir",
        "\(place)/shared-data", "--skip-add-to-recently-opened", "--disable-workspace-trust", "--skip-welcome",
        "--skip-release-notes", "--disable-telemetry", "--disable-updates", "--use-inmemory-secretstorage",
        "--new-window",
      ] + opened, documents: [], environment: ["VSCODE_PORTABLE": place],
      windows: InventedWindows(
        folder: path, names: Set(names + [Self.editorTitleWhileItLoads]), form: .namesJoined(by: " — ")))
  }

  private static let editorTitleWhileItLoads = "Visual Studio Code"

  private static func name(_ path: String) -> String { URL(filePath: path).lastPathComponent }

  private static func stem(_ name: String) -> String { URL(filePath: name).deletingPathExtension().lastPathComponent }

  func chrome() throws -> AppLaunch {
    let profile = ProfileLock.profile(in: nextPlace(ProfileLock.folderPrefix))
    try PrivateFile.makeFolder(profile)
    return AppLaunch(
      app: .chrome,
      arguments: [
        "--user-data-dir=\(profile)", "--use-mock-keychain", "--no-first-run", "--no-default-browser-check",
        "--disable-search-engine-choice-screen", "--hide-crash-restore-bubble", "--disable-sync",
        "--disable-default-apps", "--disable-extensions", "--disable-component-update",
        "--disable-background-networking", "--metrics-recording-only", "--disable-breakpad",
        "--disable-domain-reliability", "--no-pings", "--new-window", ProofPages.start.address,
      ], documents: [], environment: [:],
      windows: InventedWindows(folder: path, names: [], form: .oneName, pages: ProofPages.all), profile: profile)
  }

  private func nextPlace(_ prefix: String) -> String {
    var number = 1
    while FileManager.default.fileExists(atPath: "\(path)/\(prefix)\(number)") { number += 1 }
    return "\(path)/\(prefix)\(number)"
  }
}
