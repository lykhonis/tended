import Foundation
import Testing
import TrackerCore

@testable import TrackerApp

@Suite struct PlaceWordsTests {
  @Test func aFolderShowsTheLastPartOfItsPath() {
    let places: [WorkPlace] = [.folder("/work/shop"), .folder("/play/notes/"), .folder("/")]
    #expect(
      PlaceWords.names(of: places) == [
        .folder("/work/shop"): "shop", .folder("/play/notes/"): "notes", .folder("/"): "/",
      ])
  }

  @Test func aSharedFolderIsNamedAsAFolderAndIsTheOnlyPlaceThatIsShared() {
    let shared = WorkPlace.sharedFolder("/work/both")
    #expect(PlaceWords.names(of: [shared]) == [shared: "both"])
    #expect(PlaceWords.isShared(shared))
    for place in [WorkPlace.folder("/work/both"), .noFolder, .otherApps] { #expect(!PlaceWords.isShared(place)) }
  }

  @Test func foldersThatEndAlikeShowThePartBeforeToo() {
    let places: [WorkPlace] = [.folder("/home/work/api"), .sharedFolder("/home/play/api"), .folder("/home/work/shop")]
    #expect(
      PlaceWords.names(of: places) == [
        .folder("/home/work/api"): "work/api", .sharedFolder("/home/play/api"): "play/api",
        .folder("/home/work/shop"): "shop",
      ])
  }

  @Test func foldersInFrontAreAddedUntilTheNamesDiffer() {
    let places: [WorkPlace] = [.folder("/one/src/api"), .folder("/two/src/api"), .sharedFolder("/two/lib/api")]
    #expect(
      PlaceWords.names(of: places) == [
        .folder("/one/src/api"): "one/src/api", .folder("/two/src/api"): "two/src/api",
        .sharedFolder("/two/lib/api"): "lib/api",
      ])
  }

  @Test func oneFolderThatIsSharedForAPartOfTheDayHasOneName() {
    #expect(
      PlaceWords.names(of: [.folder("/work/api"), .sharedFolder("/work/api")]) == [
        .folder("/work/api"): "api", .sharedFolder("/work/api"): "api",
      ])
  }

  @Test func aFolderWithNothingBeforeItKeepsItsName() {
    #expect(
      PlaceWords.names(of: [.folder("/api"), .folder("/work/api")]) == [
        .folder("/api"): "api", .folder("/work/api"): "work/api",
      ])
  }

  @Test func theOtherPlacesHaveTheirWords() {
    #expect(PlaceWords.names(of: [.noFolder, .otherApps]) == [.noFolder: "No folder", .otherApps: "Other apps"])
    #expect(PlaceWords.you == "You" && PlaceWords.agents == "Agents")
    #expect(PlaceWords.noClient == "No client" && PlaceWords.shared == "Shared")
  }

  @Test(arguments: [
    (0, "en_US", "0m"), (59, "en_US", "0m"), (60, "en_US", "1m"), (3599, "en_US", "59m"), (9600, "en_US", "2h 40m"),
    (9600, "es_ES", "2 h 40 min"),
  ])
  func aLengthShowsHoursAndMinutesAsTheLocaleWritesThem(seconds: Int, locale: String, text: String) {
    #expect(PlaceWords.length(seconds: seconds, locale: Locale(identifier: locale)) == text)
  }
}
