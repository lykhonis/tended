import Testing

@testable import TrackerApp

@MainActor @Suite struct NoticeMarkTests {
  private let mark = NoticeMark()

  @Test func aNoticeIsUnseenUntilItIsShown() {
    #expect(!mark.isUnseen)
    mark.noticed(version: 2)
    #expect(mark.isUnseen)
    mark.shown(version: 2)
    #expect(!mark.isUnseen)
  }

  @Test func theSameNoticeStaysSeenAndALaterOneIsNew() {
    mark.noticed(version: 2)
    mark.shown(version: 2)
    mark.noticed(version: 2)
    #expect(!mark.isUnseen)
    mark.noticed(version: 3)
    #expect(mark.isUnseen)
  }

  @Test func aNoticeThatGoesIsNotUnseen() {
    mark.noticed(version: 2)
    mark.noticed(version: nil)
    #expect(!mark.isUnseen)
  }

  @Test(arguments: [false, true])
  func aNoticeOfAnEarlierVersionStaysSeen(wasShown: Bool) {
    mark.noticed(version: 3)
    if wasShown { mark.shown(version: 3) }
    mark.noticed(version: 5)
    mark.shown(version: 5)
    mark.noticed(version: 3)
    #expect(!mark.isUnseen)
    mark.shown(version: 3)
    mark.noticed(version: 5)
    #expect(!mark.isUnseen)
  }

  @Test func showingALowerVersionLeavesTheNoticeUnseen() {
    mark.noticed(version: 5)
    mark.shown(version: 4)
    #expect(mark.isUnseen)
  }
}
