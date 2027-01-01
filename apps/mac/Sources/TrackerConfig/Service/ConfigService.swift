import Foundation
import TrackerCore

/// The only code that accepts a change of the configuration, from the file and from the app alike. The store is the
/// record, and the file follows it: a change of the app is stored before it is written.
///
/// A look and a restore wait between two reads. Whatever comes in during such a wait is done before they go on, and
/// they then decide anew from the file and the store. No other call waits, and nothing waits between the read that
/// decides and the last write that follows from it, so calls that meet are done one after the other.
public actor ConfigService {
  private static let quietTime = Duration.milliseconds(300)
  /// A save that replaces the file can leave a gap, and a file that is still being written can be valid.
  private static let timeToSecondRead = Duration.seconds(2)
  /// Of one look, so that a file that never rests does not hold up the start of the app.
  private static let mostReadings = 5

  private let store: any ConfigStoring
  private let files: any ConfigFiles
  private let productName: String
  private let now: @Sendable () -> Int64
  private let timeZone: @Sendable () -> TimeZone
  private let wait: @Sendable (Duration) async throws -> Void
  private let onFailure: @Sendable (any Error) -> Void
  private let onSideWork: @Sendable (ConfigSideWork, Result<Void, any Error>) -> Void

  /// What the service shows now.
  public private(set) var overview = ConfigOverview(
    state: .current, issues: [], versionInForce: nil, capture: .defaults, notice: nil, captureWidenings: [],
    conflict: nil, fileWriteFailed: false, fileDiffersFromAppLayout: false)
  /// A stream of its own for each caller: the overview as it is now, and then each time it has changed. A listener that
  /// is slow gets the latest.
  public var updates: AsyncStream<ConfigOverview> {
    let (updates, continuation) = AsyncStream.makeStream(of: ConfigOverview.self, bufferingPolicy: .bufferingNewest(1))
    let id = UUID()
    listeners[id] = continuation
    continuation.onTermination = { [weak self] _ in Task { await self?.forget(id) } }
    continuation.yield(overview)
    return updates
  }
  private(set) var listeners: [UUID: AsyncStream<ConfigOverview>.Continuation] = [:]

  /// The file as it was when the overview was made.
  private var shownFile: ConfigFileContent?
  private var shownStatus: ConfigStatus?
  /// The first version that this service accepted. The owner is told of no change before it.
  private var firstAccepted: Int?
  private var fileWriteFailed = false
  private var failedSideFiles: Set<SideFile> = []

  private var watching: Task<Void, Never>?
  private var changeCount = 0
  /// Waits until the folder is quiet, and looks. nil when no change is left to look at.
  private(set) var following: Task<Void, Never>?

  // Reading and writing files and the store blocks, so it gets a queue of its own.
  private let queue = DispatchSerialQueue(label: "config-service")
  public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

  public init(
    store: any ConfigStoring, files: any ConfigFiles, productName: String, now: @escaping @Sendable () -> Int64,
    timeZone: @escaping @Sendable () -> TimeZone, wait: @escaping @Sendable (Duration) async throws -> Void,
    onFailure: @escaping @Sendable (any Error) -> Void = ConfigFailureLog.report,
    onSideWork: @escaping @Sendable (ConfigSideWork, Result<Void, any Error>) -> Void = { _, _ in }
  ) {
    self.store = store
    self.files = files
    self.productName = productName
    self.now = now
    self.timeZone = timeZone
    self.wait = wait
    self.onFailure = onFailure
    self.onSideWork = onSideWork
  }

  deinit {
    watching?.cancel()
    for listener in listeners.values { listener.finish() }
  }

  // MARK: Looking at the file

  /// When it throws, nothing is watched, and it can be called again.
  public func start() async throws {
    watching?.cancel()
    try files.prepareFolder()
    SideFile.allCases.forEach(writeSideFile)
    let changes = try files.changes()
    let watching = Task { [weak self] in
      for await names in changes where Self.concernsConfig(names) {
        await self?.followChange()
      }
    }
    self.watching = watching
    do {
      try storeStarterText()
      try await look(isRestoring: false, givingUp: nil)
    } catch {
      watching.cancel()
      throw error
    }
  }

  /// A disk that ignores letter case finds the file under other names too, and no name means any file.
  private static func concernsConfig(_ names: Set<String>) -> Bool {
    names.isEmpty || names.contains { $0.lowercased() == ConfigFile.config.rawValue }
  }

  /// Also to be called after a wake.
  public func look() async throws {
    try await lookAndRetrySideFiles(isRestoring: false, givingUp: nil)
  }

  /// `file` is the invalid file the owner was shown; no other invalid file is replaced. In a conflict it only shows it.
  public func restoreFile(replacing file: ConfigFileID?) async throws -> RestoreResult {
    let givenUp = file == overview.invalidFile ? invalidFileShown : nil
    return switch try await lookAndRetrySideFiles(isRestoring: true, givingUp: givenUp) {
    case .written(let text): .restored(text)
    case .fileChanged: .fileChanged
    case .failed: .writeFailed
    }
  }

  @discardableResult
  private func lookAndRetrySideFiles(isRestoring: Bool, givingUp: ConfigFileContent?) async throws -> WriteResult {
    defer { failedSideFiles.forEach(writeSideFile) }
    return try await look(isRestoring: isRestoring, givingUp: givingUp)
  }

  @discardableResult
  private func look(isRestoring: Bool, givingUp givenUp: ConfigFileContent?) async throws -> WriteResult {
    var seenBefore: ConfigFileContent?
    var readings = 0
    while true {
      let found = try situationForLook()
      readings += 1
      let isGivenUp = found.file == givenUp
      if !isGivenUp, seenBefore != found.file, needsSecondRead(found.fileCase, isRestoring: isRestoring) {
        guard readings < Self.mostReadings else {
          show(found, .fileKeepsChanging)
          return .fileChanged
        }
        seenBefore = found.file
        try await wait(Self.timeToSecondRead)
        continue
      }
      switch found.fileCase {
      case .agrees, .behind:
        return bringFile(found)
      case .missing:
        show(found)
        return bringFile(found)
      case .edited(let document):
        do {
          try accept(document, from: found)
        } catch {
          show(found, .storeFailed)
          throw error
        }
      case .refused:
        if isGivenUp { return bringFile(found) }
        show(found)
      case .conflict:
        show(found)
      }
      return .fileChanged
    }
  }

  private func situationForLook() throws -> FileSituation {
    do {
      return try situation()
    } catch {
      showAgain(afterStoring: false, .storeFailed)
      throw error
    }
  }

  private func needsSecondRead(_ fileCase: FileCase, isRestoring: Bool) -> Bool {
    switch fileCase {
    case .agrees, .behind: false
    case .missing: !isRestoring
    case .edited, .refused: true
    case .conflict(let conflict): !conflict.issues.isEmpty
    }
  }

  private var invalidFileShown: ConfigFileContent? {
    overview.state == .invalid ? shownFile : nil
  }

  private func followChange() {
    changeCount += 1
    guard following == nil else { return }
    following = Task { await lookAfterChanges() }
  }

  private func lookAfterChanges() async {
    defer { following = nil }
    var seen = 0
    while seen != changeCount {
      seen = changeCount
      do {
        try await wait(Self.quietTime)
        guard seen == changeCount else { continue }
        try await look()
      } catch {
        onFailure(error)
      }
    }
  }

  // MARK: Changes made in the app

  /// `versionInForce` is the one the document was made from, so that it replaces nothing that came after it.
  public func submit(
    _ document: ConfigDocument, appliesFrom: LocalDay?, versionInForce: Int?
  ) async throws -> SubmitResult {
    if let appliesFrom, !ZoneHistory.isDay(appliesFrom) { return .noSuchDay }
    let found = try situation()
    if let refusal = refusal(of: found) { return refusal.submitResult }
    guard versionInForce == found.history.inForce?.version else { return .notLatest }
    let current = found.history.current
    let issues = Config.validate(document, current: current)
    guard issues.isEmpty else { return .invalid(issues) }
    let text = ConfigText(of: document)
    switch text.read(current: current) {
    case .issues(let issues):
      // The lines are those of a text that nobody has seen.
      return .invalid(
        issues.map { ConfigIssue(code: $0.code, path: $0.path, mark: nil, detail: $0.detail) })
    case .document(let written):
      guard written == document else { return .textWouldLoseValues }
      try keepHashOfFile(found)
      let version = try append(text, written, .app, appliesFrom: appliesFrom)
      finish(found)
      return .accepted(version: version)
    }
  }

  /// `versionInForce` is the one the owner was shown, so that nothing goes that came after it.
  public func undo(version: Int, versionInForce: Int) async throws -> UndoResult {
    let found = try situation()
    if let refusal = refusal(of: found) { return refusal.undoResult }
    let history = found.history
    guard versionInForce == history.inForce?.version,
      version == versionInForce || version == history.latestChange?.version.version
    else { return .notLatest }
    try keepHashOfFile(found)
    let outcome = try store.appendConfigUndo(
      versions: history.versionsToUndo(from: version), at: now(),
      unlessBlocked: { Config.undoBlockers(history: history, version: version, references: $0) })
    switch outcome {
    case .blocked(let blockers): return .referenced(blockers)
    case .stored:
      if case .written(let text) = finish(found) { return .undone(.holds(text)) }
      return .undone(.notWritten)
    }
  }

  /// Only for the latest version that is not undone and changed a value, which is the one the notice tells of. Versions
  /// of comments alone can follow it. Throws the error of the store when nothing was stored.
  public func applyFrom(version: Int, day: LocalDay) async throws -> ApplyFromResult {
    guard ZoneHistory.isDay(day) else { return .noSuchDay }
    guard try store.configHistory().latestChange?.version.version == version else { return .notLatest }
    try store.appendConfigApplyFrom(version: version, day: day, at: now())
    afterStoring {
      if let shownFile { show(try situation(of: shownFile), overview.lookProblem) }
    }
    // Only a look can tell whether the file is still the one that is shown.
    if overview.lookProblem != nil { followChange() }
    return .applied
  }

  /// `file` is that of the conflict the owner was shown. Throws the error of the store when nothing was stored; the
  /// conflict stays then.
  public func resolveConflict(keep side: ConflictSide, file: ConfigFileID) async throws -> ConflictResult {
    let found = try situation()
    guard case .conflict(let conflict) = found.fileCase, conflict.file == file else {
      followChange()
      return .fileChanged
    }
    switch side {
    case .app:
      return switch bringFile(found) {
      case .written: .resolved
      case .fileChanged: .fileChanged
      case .failed: .writeFailed
      }
    case .file:
      guard conflict.issues.isEmpty, case .text(let data, _) = found.file,
        case .document(let document) = ConfigText(data).read(current: found.history.current)
      else { return .fileInvalid }
      try accept(document, from: found)
      return .resolved
    }
  }

  /// The owner has seen every change that widened what is recorded up to this version. Throws the error of the store
  /// when nothing was stored.
  public func reviewCapture(through version: Int) async throws {
    try store.appendCaptureReview(version: version, at: now())
    showAgain(
      afterStoring: false, overview.lookProblem,
      captureWidenings: overview.captureWidenings.filter { $0.version > version })
  }

  private enum Refusal {
    case fileChanged, fileInvalid, fileConflict

    var submitResult: SubmitResult {
      switch self {
      case .fileChanged: .fileChanged
      case .fileInvalid: .fileInvalid
      case .fileConflict: .fileConflict
      }
    }

    var undoResult: UndoResult {
      switch self {
      case .fileChanged: .fileChanged
      case .fileInvalid: .fileInvalid
      case .fileConflict: .fileConflict
      }
    }
  }

  /// Why the app may change nothing now. nil when the file holds no edit.
  private func refusal(of found: FileSituation) -> Refusal? {
    switch found.fileCase {
    case .agrees, .behind, .missing: return nil
    case .conflict: return .fileConflict
    case .refused where found.file == invalidFileShown: return .fileInvalid
    case .edited, .refused:
      // The change may have been reported before a look that failed, or not at all.
      followChange()
      return .fileChanged
    }
  }

  // MARK: Store, then file

  private func situation() throws -> FileSituation {
    try situation(of: files.read(.config))
  }

  private func situation(of file: ConfigFileContent) throws -> FileSituation {
    let history = try store.configHistory()
    let inForce = try history.inForce.map { ConfigText(Data(try store.configSource(version: $0.version).utf8)) }
    return FileSituation(
      file: file, history: history, inForce: inForce ?? .starter, keptHash: try store.configFileHash(),
      captureReviewedThrough: try store.captureReviewedThrough())
  }

  private func storeStarterText() throws {
    guard files.read(.config) == .missing, try store.configHistory() == ConfigHistory(versions: []) else { return }
    _ = try append(.starter, Config.empty, .app, appliesFrom: nil)
  }

  private func accept(_ document: ConfigDocument, from found: FileSituation) throws {
    guard case .text(let data, _) = found.file else { return }
    _ = try append(ConfigText(data), document, .file, appliesFrom: nil)
    finish(found)
  }

  private func append(
    _ text: ConfigText, _ document: ConfigDocument, _ origin: ConfigOrigin, appliesFrom: LocalDay?
  ) throws -> Int {
    let acceptedAt = now()
    let version = try store.appendConfigVersion(
      source: text.string, document: document, origin: origin, acceptedAt: acceptedAt,
      acceptedDay: ZoneHistory.day(at: acceptedAt, in: timeZone()), applyFrom: appliesFrom,
      fileSHA256: origin == .file ? text.sha256 : nil)
    firstAccepted = firstAccepted ?? version
    return version
  }

  /// Without it, the text in the file could later equal the text in force again and be taken for an edit.
  private func keepHashOfFile(_ found: FileSituation) throws {
    guard found.fileCase == .agrees, found.keptHash != found.inForce.sha256 else { return }
    try store.setConfigFileHash(found.inForce.sha256)
  }

  /// After a row was stored: brings the file to the text now in force. nil when the store cannot be read.
  @discardableResult
  private func finish(_ found: FileSituation) -> WriteResult? {
    var result: WriteResult?
    afterStoring(found) { result = bringFile(try situation(of: found.file)) }
    return result
  }

  /// Nothing is thrown, because the row counts. When the store cannot be read, nobody knows whether what was shown is
  /// still in force, so it is taken back, and one look does the rest later. When that one fails too, no other follows
  /// from it.
  private func afterStoring(_ found: FileSituation? = nil, _ work: () throws -> Void) {
    do {
      try work()
    } catch {
      onFailure(error)
      // Without a status of its own, the one of an earlier run is still there.
      if shownStatus == nil, let found { show(found, overview.lookProblem) }
      showAgain(afterStoring: true, overview.lookProblem)
      if var status = shownStatus {
        status.fileInForce = false
        write(status)
      }
      followChange()
    }
  }

  private enum WriteResult {
    case written(WrittenText)
    case fileChanged, failed
  }

  /// Makes the file the text in force, when it is still what was found, and keeps its hash.
  @discardableResult
  private func bringFile(_ found: FileSituation) -> WriteResult {
    if found.fileCase != .agrees {
      do {
        guard try files.replace(.config, with: found.inForce.data, ifStill: found.file) else {
          followChange()
          show(found)
          return .fileChanged
        }
      } catch {
        onFailure(error)
        fileWriteFailed = true
        show(found)
        return .failed
      }
    }
    fileWriteFailed = false
    if found.keptHash != found.inForce.sha256 {
      reporting(.keptHash) { try store.setConfigFileHash(found.inForce.sha256) }
    }
    show(
      FileSituation(
        file: .text(found.inForce.data), history: found.history, inForce: found.inForce,
        keptHash: found.inForce.sha256, captureReviewedThrough: found.captureReviewedThrough))
    return .written(found.history.hasStarterText ? .starter : .version)
  }

  @discardableResult
  private func reporting(_ work: ConfigSideWork, _ body: () throws -> Void) -> Bool {
    do {
      try body()
      onSideWork(work, .success(()))
      return true
    } catch {
      onFailure(error)
      onSideWork(work, .failure(error))
      return false
    }
  }

  // MARK: What the service shows

  private func show(_ found: FileSituation, _ lookProblem: ConfigLookProblem? = nil) {
    shownFile = found.file
    var (state, issues, conflict) = (ConfigFileState.current, [ConfigIssue](), ConfigConflict?.none)
    switch found.fileCase {
    // An edit is shown only once it is accepted.
    case .agrees, .behind, .edited: break
    // The issues could be those of a part.
    case .refused where lookProblem == .fileKeepsChanging: break
    case .missing: state = .missing
    case .refused(let found): (state, issues) = (.invalid, found)
    case .conflict(let found): (state, conflict) = (.conflict, found)
    }
    let inForce = found.history.inForce
    // A version that changed only comments or order leaves the changes before it to be shown.
    let latest = found.history.latestChange
    let notice = latest.flatMap { version, changes in
      version.version >= firstAccepted ?? .max
        ? ConfigNotice(
          version: version.version, changes: changes, appliesFrom: version.appliesFrom,
          undoLeavesStarter: found.history.withoutLatestChange().hasStarterText) : nil
    }
    show(
      ConfigOverview(
        state: state, issues: issues, versionInForce: inForce?.version, capture: inForce?.document.capture ?? .defaults,
        notice: notice,
        captureWidenings: found.history.captureWidenings(above: found.captureReviewedThrough), conflict: conflict,
        fileWriteFailed: fileWriteFailed,
        fileDiffersFromAppLayout: found.inForce.sha256 != ConfigText(of: found.history.current).sha256,
        lookProblem: lookProblem, invalidFile: state == .invalid ? found.fileID : nil))
    write(
      ConfigStatus(
        state: state, fileSHA256: found.fileSHA256, fileInForce: found.fileCase == .agrees,
        isFileLinked: found.isFileLinked, version: inForce?.version,
        appliesFrom: (latest?.version ?? inForce)?.appliesFrom, changes: latest?.changes ?? [],
        issues: issues + (conflict?.issues ?? []), conflict: conflict?.changes ?? []))
  }

  /// The rest stays as the last look that could read the store has found it, and what is in force too, unless a row was
  /// stored since.
  private func showAgain(
    afterStoring: Bool, _ lookProblem: ConfigLookProblem?, captureWidenings: [CaptureWidening]? = nil
  ) {
    show(
      ConfigOverview(
        state: overview.state, issues: overview.issues,
        versionInForce: afterStoring ? nil : overview.versionInForce,
        capture: afterStoring ? .defaults : overview.capture, notice: afterStoring ? nil : overview.notice,
        captureWidenings: captureWidenings ?? overview.captureWidenings,
        conflict: overview.conflict, fileWriteFailed: overview.fileWriteFailed,
        fileDiffersFromAppLayout: overview.fileDiffersFromAppLayout, lookProblem: lookProblem,
        invalidFile: overview.invalidFile))
  }

  private func show(_ new: ConfigOverview) {
    guard new != overview else { return }
    overview = new
    for listener in listeners.values { listener.yield(new) }
  }

  private func forget(_ listener: UUID) { listeners[listener] = nil }

  private func write(_ status: ConfigStatus) {
    guard status != shownStatus else { return }
    reporting(.status) {
      _ = try files.replace(.status, with: status.text(writtenAt: now()), ifStill: nil)
      shownStatus = status
    }
  }

  private enum SideFile: CaseIterable {
    case schema, guide

    var file: ConfigFile {
      switch self {
      case .schema: .schema
      case .guide: .guide
      }
    }

    var work: ConfigSideWork {
      switch self {
      case .schema: .schema
      case .guide: .guide
      }
    }

    func content(paths: ConfigPaths, productName: String) -> Data {
      switch self {
      case .schema: Config.jsonSchema()
      case .guide: Data(Config.guide(paths: paths, productName: productName).utf8)
      }
    }
  }

  private func writeSideFile(_ side: SideFile) {
    let content = side.content(paths: files.paths, productName: productName)
    let isWritten = reporting(side.work) {
      guard files.read(side.file) != .text(content) else { return }
      _ = try files.replace(side.file, with: content, ifStill: nil)
    }
    if isWritten { failedSideFiles.remove(side) } else { failedSideFiles.insert(side) }
  }
}
