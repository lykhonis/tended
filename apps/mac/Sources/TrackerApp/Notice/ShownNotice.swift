struct ShownNotice: Equatable {
  let words: NoticeWords?
  let takenBack: NoticeWords?
  let banner: Banner?

  /// nil when there is nothing to show.
  init?(words: NoticeWords?, takenBack: NoticeWords? = nil, banner: Banner? = nil) {
    guard words != nil || takenBack != nil || banner != nil else { return nil }
    (self.words, self.takenBack, self.banner) = (words, takenBack, banner)
  }
}
