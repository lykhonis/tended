import Foundation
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

  func removeUnusedFolders(and ownFolder: String? = nil) throws {
    let ofThisRun = state.withLock { $0.ofThisRun }
    let ownFolders = [ownFolder].compactMap(\.self)
    // The folders of this run go also when a list cannot be read.
    let listed = Result { try listFolders(ownFolders) }
    try removeFolders(ofThisRun.map(\.folder) + ownFolders, unusedBy: ofThisRun)
    let withoutAnApp = try listed.get()
    let all = try all()
    try removeFolders(all.map(\.folder) + withoutAnApp, unusedBy: all)
    let used = all.filter(isRunning).map(\.folder)
    let kept = try all.filter { try isRunning($0) || !used.contains($0.folder) && isLeft($0.folder) }
    try list.remember(startedApps: kept)
    try list.remember(heldFolders: withoutAnApp.filter { try !kept.map(\.folder).contains($0) && isLeft($0) })
  }

  private func listFolders(_ folders: [String]) throws -> [String] {
    let all = Set(try list.heldFolders() + folders).sorted()
    try list.remember(heldFolders: all)
    return all
  }

  func leftovers() throws -> [Leftover] {
    let ofApps = try list.startedApps().map {
      Leftover(app: $0.app, folder: $0.folder, isInUse: try isRunning($0) || isHeld($0.folder))
    }
    return try ofApps
      + list.heldFolders().map { Leftover(app: .chrome, folder: $0, isInUse: try isHeld($0)) }
  }

  private func all() throws -> [StartedApp] {
    let listed = try list.startedApps()
    return listed + state.withLock { $0.ofThisRun }.filter { !listed.contains($0) }
  }

  private func removeFolders(_ folders: [String], unusedBy apps: [StartedApp]) throws {
    guard try PrivateFile.isOwnFolder(invented) else { return }
    let used = apps.filter(isRunning).map(\.folder).filter(isFolderOfTheProof)
    for folder in Set(folders.filter(isFolderOfTheProof)).subtracting(used) where try !isHeld(folder) {
      // A folder that stays is still in a list, so it is named and tried again.
      try? ProofFiles(path: folder).remove()
    }
    try PrivateFile.removeEmptyFolder(invented)
  }

  private func isLeft(_ folder: String) throws -> Bool {
    guard isFolderOfTheProof(folder), try PrivateFile.isOwnFolder(invented) else { return false }
    return FileManager.default.fileExists(atPath: folder)
  }

  private func isHeld(_ folder: String) throws -> Bool {
    guard isFolderOfTheProof(folder), try PrivateFile.isOwnFolder(invented) else { return false }
    return try ProfileLock.isHeld(below: folder) { processes.startTime($0) != nil }
  }

  private func isFolderOfTheProof(_ folder: String) -> Bool {
    let start = "\(invented)/".utf8
    guard folder.utf8.starts(with: start) else { return false }
    let name = Array(folder.utf8.dropFirst(start.count))
    return !name.isEmpty && !name.contains(UInt8(ascii: "/")) && !name.contains(0)
      && !name.elementsEqual(".".utf8) && !name.elementsEqual("..".utf8)
  }
}
