import TrackerConfig

enum UndoWords {
  static func caution(_ notice: ConfigNotice, versionInForce: Int) -> String? {
    let sentences = [
      versionInForce == notice.version ? nil : "Undo also takes back the later edits of comments.",
      notice.undoLeavesStarter ? "Undo replaces the file with the starter file." : nil,
    ].compactMap(\.self)
    return sentences.isEmpty ? nil : sentences.joined(separator: " ")
  }

  static func refusal(_ result: UndoResult) -> String? {
    switch result {
    case .undone: nil
    case .notLatest: "The configuration changed again. The change was not undone."
    case .referenced(let ids):
      "\(ids.joined(separator: ", ")) \(ids.count == 1 ? "is" : "are") used by a correction, a pin or a saved report. "
        + "The change cannot be undone."
    case .fileChanged: "The file was edited. The change was not undone."
    case .fileInvalid: "The file has an error. The change was not undone."
    case .fileConflict: "The file was edited before the app could write its change. The change was not undone."
    }
  }
}
