import Foundation
import Synchronization
import TrackerCore

/// What must be in force and in the file, told from nothing but what happened: saves of the owner, rows of the store and
/// writes of the service. It knows no table; it records each thing that must never happen.
final class Journal: Sendable {
  enum Event: Sendable {
    case saved(String?)
    case read(String?)
    case wrote(String, over: String?)
    case stored(String, ConfigDocument, ConfigOrigin, day: LocalDay)
    case undone(Int)
    case applied(Int, day: LocalDay)
    case kept(String)
  }

  private struct Version {
    let text: String
    let document: ConfigDocument
    var day: LocalDay
    var isUndone = false
  }

  private struct State {
    var versions: [Version] = []
    /// How many versions there were when the service started.
    var versionsAtStart = 0
    var file: String?
    /// An edit of the owner that is in the file and that nobody has accepted, written over or found equal yet.
    var edit: String?
    /// The file when the service read it last, and the edit in it.
    var read: (file: String?, edit: String?)
    /// The hash of the file when it last agreed with the store.
    var agreed: String?
    /// The text that the owner has given up, by a choice in the app.
    var givenUp: String?
    var isFileChosen = false
    var submitted = 0
    var problems: [String] = []
    var log: [String] = []
    /// Every text the owner has saved.
    var saved: [String] = []

    var inForce: String { versions.last { !$0.isUndone }?.text ?? emptyText }
    /// The number of the latest version that counts and has other values than the one before it.
    var latestChange: Int? {
      let counted = versions.indices.filter { !versions[$0].isUndone }
      let before = [Config.empty] + counted.map { versions[$0].document }
      return zip(counted, before).filter { versions[$0].document != $1 }.last.map { $0.0 + 1 }
    }
    var isWriteOpen: Bool { !versions.isEmpty && agreed != sha(inForce) }

  }

  private let state = Mutex(State())

  var inForce: String { state.withLock { $0.inForce } }
  var capture: CaptureSettings {
    state.withLock { state in state.versions.last { !$0.isUndone }?.document.capture ?? .defaults }
  }
  var edit: String? { state.withLock { $0.edit } }
  var isWriteOpen: Bool { state.withLock { $0.isWriteOpen } }
  var problems: [String] { state.withLock { $0.problems } }
  var latest: Int? { state.withLock { state in state.versions.lastIndex { !$0.isUndone }.map { $0 + 1 } } }
  func latest(below version: Int) -> Int? {
    state.withLock { state in state.versions.prefix(max(0, version - 1)).lastIndex { !$0.isUndone }.map { $0 + 1 } }
  }
  var latestChange: Int? { state.withLock { $0.latestChange } }
  /// The version whose changes the owner has to be shown, and its day.
  var notice: (version: Int, day: LocalDay)? {
    state.withLock { state in
      guard let latest = state.latestChange, latest > state.versionsAtStart else { return nil }
      return (latest, state.versions[latest - 1].day)
    }
  }
  /// From when the values in force apply, by the last change of any.
  var appliesFrom: LocalDay? {
    state.withLock { state in
      (state.latestChange ?? state.versions.lastIndex { !$0.isUndone }.map { $0 + 1 }).map {
        state.versions[$0 - 1].day
      }
    }
  }
  /// The rate of the first client on a day, or what it would be without the latest change: each version that has started
  /// lays its own change over the ones before it.
  func rate(on day: LocalDay, withoutLatestChange: Bool = false) -> Decimal? {
    state.withLock { state in
      let end = withoutLatestChange ? (state.latestChange ?? state.versions.count + 1) - 1 : state.versions.count
      var (before, result) = (Decimal?.none, Decimal?.none)
      for version in state.versions.prefix(end) where !version.isUndone {
        let rate = version.document.clients.first { $0.id == "client-a" }?.terms.rate?.perHour
        if version.day <= day, rate != before { result = rate }
        before = rate
      }
      return result
    }
  }
  var log: [String] { state.withLock { $0.log } }
  var saved: [String] { state.withLock { $0.saved } }
  var submitted: Int { state.withLock { $0.submitted } }

  /// While the owner chooses the app's version over this text of the file, or the file.
  func choosing(givingUp text: String? = nil, file: Bool = false) {
    state.withLock {
      $0.givenUp = text
      $0.isFileChosen = file
    }
  }

  func serviceStarts() { state.withLock { $0.versionsAtStart = $0.versions.count } }

  func add(_ event: Event) {
    state.withLock { state in
      state.log.append("\(event)")
      // A file that agrees with the store holds no edit.
      defer { if state.edit == state.inForce, state.agreed == sha(state.inForce) { state.edit = nil } }
      switch event {
      case .saved(let text):
        state.file = text
        state.edit = text
        if let text { state.saved.append(text) }
      case .read(let text):
        state.read = (text, state.edit)
      case .wrote(let text, let replaced):
        if text != state.inForce { state.problems.append("wrote a text that is not in force") }
        // An unread edit goes only by a choice, or when the owner put back the very text the app was about to replace.
        let isPutBack = state.isWriteOpen && replaced.map(sha) == state.agreed
        if let edit = state.edit, edit != text, edit != state.givenUp, !isPutBack {
          state.problems.append("wrote over an edit")
        }
        if replaced != state.file { state.problems.append("wrote over something unknown") }
        state.file = text
        state.edit = nil
        state.read = (text, nil)
      case .stored(let text, let document, .file, let day):
        if text != state.read.edit { state.problems.append("stored an edit that is not in the file") }
        if state.isWriteOpen, !state.isFileChosen { state.problems.append("took back a change of the app") }
        state.versions.append(Version(text: text, document: document, day: day))
        state.agreed = sha(text)
        if state.edit == text { state.edit = nil }
      case .stored(let text, let document, .app, let day):
        if let edit = state.read.edit, edit != state.inForce, sha(edit) != state.agreed {
          state.problems.append("stored a change of the app beside an unread edit")
        }
        state.versions.append(Version(text: text, document: document, day: day))
        state.submitted += 1
      case .undone(let version):
        if version != (state.versions.lastIndex { !$0.isUndone }).map({ $0 + 1 }) {
          state.problems.append("undid a version that is not the latest")
        }
        state.versions[version - 1].isUndone = true
      case .applied(let version, let day):
        if version != state.latestChange { state.problems.append("moved a version that is not the latest change") }
        state.versions[version - 1].day = day
      case .kept(let hash):
        if hash != state.read.file.map(sha) { state.problems.append("kept a hash that is not of the file") }
        state.agreed = hash
        if state.edit.map(sha) == hash { state.edit = nil }
      }
    }
  }
}
