struct TakenBack: Equatable {
  let changes: [String]
  let versionInForce: Int
  var holdsStarter: Bool

  mutating func took(versionInForce version: Int) {
    if version > versionInForce { holdsStarter = false }
  }

  func words(fileIsCurrent: Bool) -> NoticeWords {
    NoticeWords(
      text: "Change undone", detail: holdsStarter && fileIsCurrent ? "The file now holds the starter file." : nil,
      changes: changes)
  }
}
