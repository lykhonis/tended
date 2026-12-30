import TrackerCore

/// Why a text gives no tree.
struct Refusal: Error {
  let issues: [FoundIssue]

  init(_ issues: [FoundIssue]) {
    self.issues = issues
  }

  init(_ code: ConfigIssueCode, _ mark: SourceMark?, _ detail: String) {
    self.init([FoundIssue(code: code, place: [], mark: mark, detail: detail)])
  }
}
