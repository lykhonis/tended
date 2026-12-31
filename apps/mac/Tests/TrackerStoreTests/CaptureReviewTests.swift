import Testing
import TrackerCore
import TrackerStore

@Suite struct CaptureReviewTests {
  private let file: TemporaryDatabase
  private let store: ConfigStore
  private let plain: PlainConnection

  init() throws {
    file = try TemporaryDatabase()
    store = ConfigStore(database: try file.open())
    plain = try PlainConnection(path: file.path)
    for _ in 1...3 {
      _ = try store.appendConfigVersion(
        source: "version: 1\n", document: Config.empty, origin: .file, acceptedAt: 1, acceptedDay: "2026-01-01",
        applyFrom: nil, fileSHA256: nil)
    }
  }

  @Test func theHighestReviewedVersionCounts() throws {
    #expect(try store.captureReviewedThrough() == 0)
    try store.appendCaptureReview(version: 3, at: 10)
    #expect(try store.captureReviewedThrough() == 3)
    try store.appendCaptureReview(version: 2, at: 20)
    #expect(try store.captureReviewedThrough() == 3)
    #expect(try plain.dump("capture_review") == [["2", "20"], ["3", "10"]])
  }

  @Test func aSecondReviewOfAVersionChangesNothing() throws {
    try store.appendCaptureReview(version: 2, at: 10)
    try store.appendCaptureReview(version: 2, at: 20)
    for statement in ["INSERT", "INSERT OR REPLACE", "REPLACE"] {
      #expect(try plain.execute("\(statement) INTO capture_review VALUES (2, 30)") == 0)
    }
    #expect(try plain.dump("capture_review") == [["2", "10"]])
  }

  @Test func aVersionThatIsNotThereIsNotReviewed() throws {
    #expect(throws: (any Error).self) { try store.appendCaptureReview(version: 4, at: 10) }
    #expect(try store.captureReviewedThrough() == 0)
  }

  @Test(arguments: [
    "UPDATE capture_review SET at = 20", "UPDATE OR REPLACE capture_review SET version = 3",
    "DELETE FROM capture_review", "DELETE FROM capture_review WHERE version = 2",
  ])
  func aReviewIsNeitherChangedNorDeleted(sql: String) throws {
    try store.appendCaptureReview(version: 2, at: 10)
    #expect(throws: PlainSQLError.self) { try plain.execute(sql) }
    #expect(try plain.dump("capture_review") == [["2", "10"]])
  }
}
