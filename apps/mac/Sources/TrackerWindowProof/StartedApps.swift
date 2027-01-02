import Synchronization

final class StartedApps: Sendable {
  private struct State {
    var ofThisRun: [StartedApp] = []
    var toQuit: [StartedApp] = []
  }

  private let list: ProofFolder
  private let processes: ProcessTable
  private let invented: String
  private let state = Mutex(State())

  init(list: ProofFolder, processes: ProcessTable, invented: String) {
    self.list = list
    self.processes = processes
    self.invented = invented
  }

  var toQuit: [StartedApp] { state.withLock { $0.toQuit }.filter(isRunning) }

  func isRunning(_ app: StartedApp) -> Bool { processes.startTime(app.processID) == app.startTime }

  func add(_ app: StartedApp) throws {
    state.withLock { state in
      state.ofThisRun.append(app)
      state.toQuit.append(app)
    }
    try list.remember(startedApps: all())
  }

  func haveBeenAsked(_ apps: [StartedApp]) {
    state.withLock { $0.toQuit.removeAll(where: apps.contains) }
  }

  func removeUnusedFolders(and ownFolder: String? = nil) throws -> [StartedApp] {
    let ofThisRun = state.withLock { $0.ofThisRun }
    // The folders of this run go first, so that a list that cannot be read does not keep them.
    try removeFolders(ofThisRun.map(\.folder) + [ownFolder].compactMap(\.self), unusedBy: ofThisRun)
    let all = try all()
    try removeFolders(all.map(\.folder), unusedBy: all)
    let running = all.filter(isRunning)
    try list.remember(startedApps: running)
    return running
  }

  private func all() throws -> [StartedApp] {
    let listed = try list.startedApps()
    return listed + state.withLock { $0.ofThisRun }.filter { !listed.contains($0) }
  }

  private func removeFolders(_ folders: [String], unusedBy apps: [StartedApp]) throws {
    guard try PrivateFile.isOwnFolder(invented) else { return }
    let used = apps.filter(isRunning).map(\.folder).filter(isFolderOfTheProof)
    for folder in Set(folders.filter(isFolderOfTheProof)).subtracting(used) {
      try ProofFiles(path: folder).remove()
    }
    try PrivateFile.removeEmptyFolder(invented)
  }

  private func isFolderOfTheProof(_ folder: String) -> Bool {
    let start = "\(invented)/".utf8
    guard folder.utf8.starts(with: start) else { return false }
    let name = Array(folder.utf8.dropFirst(start.count))
    return !name.isEmpty && !name.contains(UInt8(ascii: "/")) && !name.contains(0)
      && !name.elementsEqual(".".utf8) && !name.elementsEqual("..".utf8)
  }
}
